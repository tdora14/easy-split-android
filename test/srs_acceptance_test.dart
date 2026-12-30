import 'package:easy_split/core/data/easy_split_repository.dart';
import 'package:easy_split/core/data/local_easy_split_repository.dart';
import 'package:easy_split/core/ledger/balance_engine.dart';
import 'package:easy_split/core/ledger/currency_converter.dart';
import 'package:easy_split/core/ledger/split_calculator.dart';
import 'package:easy_split/core/models/models.dart';
import 'package:easy_split/core/services/ocr_service.dart';
import 'package:easy_split/core/services/report_service.dart';
import 'package:easy_split/core/services/upi_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Automated verification of SRS §11 Test Cases TC-01 through TC-15
/// and SRS §7 calculation invariants.
void main() {
  late LocalEasySplitRepository repo;

  setUp(() async {
    repo = LocalEasySplitRepository(persistToPrefs: false);
    await repo.initialize();
  });

  test('TC-01: Register a new user and complete profile', () async {
    final user = await repo.register(
      fullName: 'Meera Iyer',
      email: 'meera@example.com',
      passwordOrOtp: 'secure123',
      defaultCurrency: 'INR',
      upiId: 'meera@okaxis',
    );
    expect(user.fullName, 'Meera Iyer');
    expect(user.defaultCurrency, 'INR');
    expect(user.upiId, 'meera@okaxis');

    final updated = await repo.updateProfile(
      user.copyWith(fullName: 'Meera K. Iyer', defaultCurrency: 'USD'),
    );
    expect(updated.fullName, 'Meera K. Iyer');
    expect(updated.defaultCurrency, 'USD');
  });

  test('TC-02: Create group and invite member with tracked invitation status', () async {
    final aarav = await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final group = await repo.createGroup(
      actorUserId: aarav.userId,
      groupName: 'Coorg Coffee Estate',
      category: 'Trip',
      baseCurrency: 'INR',
      inviteeIdentifiers: ['priya@easysplit.demo'],
    );
    expect(group.groupName, 'Coorg Coffee Estate');

    final snap = await repo.loadSnapshot();
    final inv = snap.invitations.firstWhere(
      (i) =>
          i.groupId == group.groupId &&
          i.inviteeIdentifier == 'priya@easysplit.demo',
    );
    expect(inv.status, InvitationStatus.pending);

    // Invitee accepts invitation
    await repo.respondToInvitation(
      actorUserId: 'user_priya',
      invitationId: inv.invitationId,
      accept: true,
    );
    final authorized = await repo.getAuthorizedGroup(
      groupId: group.groupId,
      actorUserId: 'user_priya',
    );
    expect(authorized.groupId, group.groupId);
  });

  test('TC-03: Equal-split expense sums exactly to total in minor units (SRS §7.2)', () {
    // SRS §7.2 example: INR 1,000.00 (100,000 paise) among 3 participants
    // => 33,334 + 33,333 + 33,333 = 100,000 paise.
    final result = SplitCalculator.calculate(
      expenseId: 'exp_eq',
      totalAmountMinor: 100000,
      splitType: SplitType.equal,
      participantIds: ['u_c', 'u_a', 'u_b'],
    );
    expect(result.remainderMinor, 1);
    expect(
      result.splits.map((s) => s.shareAmountMinor).toList(),
      [33334, 33333, 33333],
    );
    final sum = result.splits.fold<int>(0, (acc, s) => acc + s.shareAmountMinor);
    expect(sum, 100000);
  });

  test('TC-04: Exact split with invalid total is blocked with clear message', () {
    expect(
      () => SplitCalculator.calculate(
        expenseId: 'exp_bad_exact',
        totalAmountMinor: 50000,
        splitType: SplitType.exact,
        participantIds: ['u1', 'u2'],
        exactMinorByUser: {'u1': 20000, 'u2': 25000},
      ),
      throwsA(
        isA<SplitValidationException>().having(
          (e) => e.message,
          'message',
          contains('under-allocated'),
        ),
      ),
    );
  });

  test('SRS §7.3: Percentage and share-based splits distribute remainders cleanly', () {
    final pct = SplitCalculator.calculate(
      expenseId: 'exp_pct',
      totalAmountMinor: 10001,
      splitType: SplitType.percentage,
      participantIds: ['u1', 'u2', 'u3'],
      percentageByUser: {'u1': 50.0, 'u2': 25.0, 'u3': 25.0},
    );
    expect(
      pct.splits.fold<int>(0, (a, s) => a + s.shareAmountMinor),
      10001,
    );

    final shares = SplitCalculator.calculate(
      expenseId: 'exp_shares',
      totalAmountMinor: 10000,
      splitType: SplitType.shares,
      participantIds: ['u1', 'u2', 'u3'],
      sharesByUser: {'u1': 2, 'u2': 1, 'u3': 1},
    );
    expect(
      shares.splits.map((s) => s.shareAmountMinor).toList(),
      [5000, 2500, 2500],
    );
  });

  test('TC-05: Edit and void an expense recalculates balances and preserves audit history', () async {
    final aarav = await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final group = await repo.createGroup(
      actorUserId: aarav.userId,
      groupName: 'Audit Test Group',
      category: 'Friends',
      baseCurrency: 'INR',
    );
    final inv = await repo.inviteMember(
      actorUserId: aarav.userId,
      groupId: group.groupId,
      inviteeIdentifier: 'priya@easysplit.demo',
    );
    await repo.respondToInvitation(
      actorUserId: 'user_priya',
      invitationId: inv.invitationId,
      accept: true,
    );

    final created = await repo.createExpense(
      actorUserId: aarav.userId,
      groupId: group.groupId,
      description: 'Coffee',
      totalAmountMinor: 100000,
      currencyCode: 'INR',
      paidBy: aarav.userId,
      category: 'Food & Dining',
      splitType: SplitType.equal,
      expenseDate: DateTime.now(),
      participantIds: [aarav.userId, 'user_priya'],
    );

    await repo.updateExpense(
      actorUserId: aarav.userId,
      expenseId: created.expenseId,
      groupId: group.groupId,
      description: 'Coffee & Snacks',
      totalAmountMinor: 200000,
      currencyCode: 'INR',
      paidBy: aarav.userId,
      category: 'Food & Dining',
      splitType: SplitType.equal,
      expenseDate: DateTime.now(),
      participantIds: [aarav.userId, 'user_priya'],
    );

    var snap = await repo.loadSnapshot();
    var ledger = BalanceEngine.computeGroupLedger(
      groupId: group.groupId,
      baseCurrency: 'INR',
      memberIds: [aarav.userId, 'user_priya'],
      expenses: snap.expensesByGroup[group.groupId]!,
      settlements: const [],
    );
    expect(ledger.memberBalances[aarav.userId]!.netBalanceMinor, 100000);

    await repo.voidExpense(
      actorUserId: aarav.userId,
      groupId: group.groupId,
      expenseId: created.expenseId,
      reason: 'Entered in wrong group',
    );

    snap = await repo.loadSnapshot();
    ledger = BalanceEngine.computeGroupLedger(
      groupId: group.groupId,
      baseCurrency: 'INR',
      memberIds: [aarav.userId, 'user_priya'],
      expenses: snap.expensesByGroup[group.groupId]!,
      settlements: const [],
    );
    expect(ledger.memberBalances[aarav.userId]!.netBalanceMinor, 0);

    final auditActions = snap.auditLogsByGroup[group.groupId]!
        .where((a) => a.entityId == created.expenseId)
        .map((a) => a.action)
        .toList();
    expect(auditActions, containsAll(['created', 'edited', 'voided']));
  });

  test('TC-06 & SRS §7.5: Worked example net balances and suggested settlements', () {
    // Member A pays ₹3,000.00 split equally among A, B, C => A:+2000, B:-1000, C:-1000
    final split = SplitCalculator.calculate(
      expenseId: 'exp_worked',
      totalAmountMinor: 300000,
      splitType: SplitType.equal,
      participantIds: ['A', 'B', 'C'],
    );
    final exp = ExpenseRecord(
      expenseId: 'exp_worked',
      groupId: 'g1',
      description: 'Group Dinner',
      totalAmountMinor: 300000,
      currencyCode: 'INR',
      paidBy: 'A',
      category: 'Food & Dining',
      splitType: SplitType.equal,
      expenseDate: DateTime(2026, 12, 30),
      createdBy: 'A',
      createdAt: DateTime(2026, 12, 30),
      updatedAt: DateTime(2026, 12, 30),
      splits: split.splits,
    );

    final ledgerBefore = BalanceEngine.computeGroupLedger(
      groupId: 'g1',
      baseCurrency: 'INR',
      memberIds: ['A', 'B', 'C'],
      expenses: [exp],
      settlements: const [],
    );

    expect(ledgerBefore.memberBalances['A']!.netBalanceMinor, 200000);
    expect(ledgerBefore.memberBalances['B']!.netBalanceMinor, -100000);
    expect(ledgerBefore.memberBalances['C']!.netBalanceMinor, -100000);
    expect(ledgerBefore.suggestedTransfers.length, 2);
    expect(ledgerBefore.suggestedTransfers[0].fromUserId, 'B');
    expect(ledgerBefore.suggestedTransfers[0].toUserId, 'A');
    expect(ledgerBefore.suggestedTransfers[0].amountMinor, 100000);
    expect(ledgerBefore.suggestedTransfers[1].fromUserId, 'C');
    expect(ledgerBefore.suggestedTransfers[1].toUserId, 'A');
    expect(ledgerBefore.suggestedTransfers[1].amountMinor, 100000);

    // Confirm both settlements => all balances zero
    final settlements = [
      SettlementRecord(
        settlementId: 's1',
        groupId: 'g1',
        paidBy: 'B',
        paidTo: 'A',
        amountMinor: 100000,
        currencyCode: 'INR',
        paymentMode: PaymentMode.cash,
        paymentStatus: PaymentStatus.confirmed,
        idempotencyKey: 'k1',
        createdAt: DateTime(2026, 12, 30),
      ),
      SettlementRecord(
        settlementId: 's2',
        groupId: 'g1',
        paidBy: 'C',
        paidTo: 'A',
        amountMinor: 100000,
        currencyCode: 'INR',
        paymentMode: PaymentMode.bank,
        paymentStatus: PaymentStatus.confirmed,
        idempotencyKey: 'k2',
        createdAt: DateTime(2026, 12, 30),
      ),
    ];

    final ledgerAfter = BalanceEngine.computeGroupLedger(
      groupId: 'g1',
      baseCurrency: 'INR',
      memberIds: ['A', 'B', 'C'],
      expenses: [exp],
      settlements: settlements,
    );
    expect(ledgerAfter.memberBalances['A']!.netBalanceMinor, 0);
    expect(ledgerAfter.memberBalances['B']!.netBalanceMinor, 0);
    expect(ledgerAfter.memberBalances['C']!.netBalanceMinor, 0);
    expect(ledgerAfter.suggestedTransfers, isEmpty);
  });

  test('TC-07: Partial settlement only reduces balance when confirmed', () {
    final split = SplitCalculator.calculate(
      expenseId: 'e1',
      totalAmountMinor: 200000,
      splitType: SplitType.equal,
      participantIds: ['A', 'B'],
    );
    final exp = ExpenseRecord(
      expenseId: 'e1',
      groupId: 'g1',
      description: 'Hotel',
      totalAmountMinor: 200000,
      currencyCode: 'INR',
      paidBy: 'A',
      category: 'Stay & Rent',
      splitType: SplitType.equal,
      expenseDate: DateTime(2026, 12, 30),
      createdBy: 'A',
      createdAt: DateTime(2026, 12, 30),
      updatedAt: DateTime(2026, 12, 30),
      splits: split.splits,
    );

    final pendingPartial = SettlementRecord(
      settlementId: 'sp1',
      groupId: 'g1',
      paidBy: 'B',
      paidTo: 'A',
      amountMinor: 40000,
      currencyCode: 'INR',
      paymentMode: PaymentMode.upi,
      paymentStatus: PaymentStatus.pending,
      idempotencyKey: 'idem_p1',
      createdAt: DateTime(2026, 12, 30),
    );
    final confirmedPartial = SettlementRecord(
      settlementId: 'sc1',
      groupId: 'g1',
      paidBy: 'B',
      paidTo: 'A',
      amountMinor: 30000,
      currencyCode: 'INR',
      paymentMode: PaymentMode.cash,
      paymentStatus: PaymentStatus.confirmed,
      idempotencyKey: 'idem_c1',
      createdAt: DateTime(2026, 12, 30),
    );

    final ledger = BalanceEngine.computeGroupLedger(
      groupId: 'g1',
      baseCurrency: 'INR',
      memberIds: ['A', 'B'],
      expenses: [exp],
      settlements: [pendingPartial, confirmedPartial],
    );
    // B owed ₹1,000; only ₹300 confirmed reduces debt => B owes ₹700 (70,000 paise).
    expect(ledger.memberBalances['B']!.netBalanceMinor, -70000);
    expect(ledger.memberBalances['A']!.netBalanceMinor, 70000);
  });

  test('TC-08: Duplicate settlement submission prevented via idempotencyKey', () async {
    final aarav = await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final first = await repo.recordSettlement(
      actorUserId: aarav.userId,
      groupId: 'grp_goa_trip',
      paidBy: 'user_priya',
      paidTo: aarav.userId,
      amountMinor: 50000,
      currencyCode: 'INR',
      paymentMode: PaymentMode.cash,
      idempotencyKey: 'unique_tx_key_001',
      confirmImmediately: true,
    );
    final duplicate = await repo.recordSettlement(
      actorUserId: aarav.userId,
      groupId: 'grp_goa_trip',
      paidBy: 'user_priya',
      paidTo: aarav.userId,
      amountMinor: 50000,
      currencyCode: 'INR',
      paymentMode: PaymentMode.cash,
      idempotencyKey: 'unique_tx_key_001',
      confirmImmediately: true,
    );
    expect(duplicate.settlementId, first.settlementId);
    final snap = await repo.loadSnapshot();
    final matches = snap.settlementsByGroup['grp_goa_trip']!
        .where((s) => s.idempotencyKey == 'unique_tx_key_001')
        .length;
    expect(matches, 1);
  });

  test('TC-09: Initiate UPI payment opens URI and NEVER falsely marks paid', () async {
    Uri? capturedUri;
    final handoff = await UpiService.launchUpiApp(
      payeeVpa: 'aarav.sharma@okhdfcbank',
      payeeName: 'Aarav Sharma',
      amountMinor: 125050,
      transactionRef: 'ESREF001',
      note: 'Goa trip split',
      launcher: (uri) async {
        capturedUri = uri;
        return true;
      },
    );

    expect(handoff.launched, isTrue);
    expect(capturedUri?.scheme, 'upi');
    expect(capturedUri?.queryParameters['pa'], 'aarav.sharma@okhdfcbank');
    expect(capturedUri?.queryParameters['am'], '1250.50');
    expect(capturedUri?.queryParameters['cu'], 'INR');
    expect(handoff.resultingStatus, PaymentStatus.pending);

    // Repository enforces UPI starts as pending even if caller passes confirmImmediately: true
    final aarav = await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final saved = await repo.recordSettlement(
      actorUserId: aarav.userId,
      groupId: 'grp_goa_trip',
      paidBy: 'user_rohan',
      paidTo: aarav.userId,
      amountMinor: 125050,
      currencyCode: 'INR',
      paymentMode: PaymentMode.upi,
      idempotencyKey: 'upi_key_tc09',
      confirmImmediately: true,
    );
    expect(saved.paymentStatus, PaymentStatus.pending);
  });

  test('TC-10: Scan receipt extracts candidate values requiring user confirmation', () {
    const receipt = '''
BENGALURU CAFE HOUSE
Date: 28/12/2026
Masala Dosa 240.00
Filter Coffee x2 160.00
CGST 10.00
SGST 10.00
Grand Total ₹420.00
''';
    final extracted = ReceiptOcrService.parseReceiptText(receipt);
    expect(extracted.merchant, 'BENGALURU CAFE HOUSE');
    expect(extracted.totalMinor, 42000);
    expect(extracted.taxMinor, 2000);
    expect(extracted.date, DateTime(2026, 12, 28));
    expect(extracted.currencyCode, 'INR');
    expect(extracted.lineItems.length, 2);
    // Must require explicit confirmation before expense creation
    expect(extracted.userConfirmed, isFalse);
  });

  test('TC-11: Multi-currency retains original values, rate, source, and effective date', () async {
    final aarav = await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final explicitRate = ExchangeRateRecord(
      rateId: 'rate_usd_inr_fixed',
      baseCurrency: 'USD',
      targetCurrency: 'INR',
      conversionRate: 85.0,
      effectiveAt: DateTime.utc(2026, 12, 30, 10, 0),
      source: 'RBI Reference Rate',
    );
    final expense = await repo.createExpense(
      actorUserId: aarav.userId,
      groupId: 'grp_goa_trip',
      description: 'International Flight Baggage',
      totalAmountMinor: 10000, // $100.00
      currencyCode: 'USD',
      paidBy: aarav.userId,
      category: 'Transport & Fuel',
      splitType: SplitType.equal,
      expenseDate: DateTime(2026, 12, 30),
      participantIds: [aarav.userId, 'user_priya'],
      explicitRate: explicitRate,
    );

    expect(expense.currencyCode, 'USD');
    expect(expense.totalAmountMinor, 10000);
    expect(expense.conversionSnapshot, isNotNull);
    expect(expense.conversionSnapshot!.baseCurrency, 'INR');
    expect(expense.conversionSnapshot!.conversionRate, 85.0);
    expect(expense.conversionSnapshot!.convertedTotalMinor, 850000);
    expect(expense.conversionSnapshot!.rateSource, 'RBI Reference Rate');
    expect(
      expense.conversionSnapshot!.rateEffectiveAt,
      DateTime.utc(2026, 12, 30, 10, 0),
    );

    // Ensure CurrencyConverter produces consistent results
    expect(
      CurrencyConverter.convertMinor(
        amountMinor: 10000,
        fromCurrency: 'USD',
        toCurrency: 'INR',
        rate: 85.0,
      ),
      850000,
    );
  });

  test('TC-12: Payment reminder is delivered within rate limit & blocks spam/quiet hours', () async {
    final aarav = await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final daytime = DateTime(2026, 12, 30, 14, 0);

    // First reminder succeeds during daytime
    final notif = await repo.sendPaymentReminder(
      actorUserId: aarav.userId,
      groupId: 'grp_goa_trip',
      recipientUserId: 'user_priya',
      owedAmountMinor: 100000,
      currencyCode: 'INR',
      now: daytime,
    );
    expect(notif.type, 'reminder');
    // Priya has includeFinancialDetailsInPush == false by default (SRS §10)
    expect(notif.message.contains('1,000'), isFalse);

    // Immediate second reminder is blocked by 24h cooldown rate limit
    expect(
      () => repo.sendPaymentReminder(
        actorUserId: aarav.userId,
        groupId: 'grp_goa_trip',
        recipientUserId: 'user_priya',
        owedAmountMinor: 100000,
        currencyCode: 'INR',
        now: daytime.add(const Duration(minutes: 10)),
      ),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          contains('Rate limit'),
        ),
      ),
    );

    // Quiet hours block reminder at 23:00
    expect(
      () => repo.sendPaymentReminder(
        actorUserId: aarav.userId,
        groupId: 'grp_goa_trip',
        recipientUserId: 'user_rohan',
        owedAmountMinor: 100000,
        currencyCode: 'INR',
        now: DateTime(2026, 12, 30, 23, 30),
      ),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          contains('quiet hours'),
        ),
      ),
    );
  });

  test('TC-13: Unauthorized user is denied access to group', () async {
    final outsider = await repo.register(
      fullName: 'Outsider User',
      email: 'outsider@example.com',
      passwordOrOtp: 'pass1234',
    );
    expect(
      () => repo.getAuthorizedGroup(
        groupId: 'grp_goa_trip',
        actorUserId: outsider.userId,
      ),
      throwsA(isA<AuthorizationException>()),
    );
    final snap = await repo.loadSnapshot();
    expect(snap.groups.any((g) => g.groupId == 'grp_goa_trip'), isFalse);
  });

  test('TC-14: Report totals reconcile with source records and clearly label currency', () async {
    await repo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final snap = await repo.loadSnapshot();
    final allExpenses = snap.expensesByGroup.values.expand((e) => e).toList();
    final allSettlements =
        snap.settlementsByGroup.values.expand((s) => s).toList();

    final report = ReportService.generate(
      reportCurrency: 'INR',
      groups: snap.groups,
      expenses: allExpenses,
      settlements: allSettlements,
      groupIdFilter: 'grp_goa_trip',
    );

    // Goa has ₹16,000 + ₹3,450 (INR = 1,945,000 paise) and $60.00 (USD = 6,000 cents)
    expect(report.originalTotalsByCurrency['INR'], 1945000);
    expect(report.originalTotalsByCurrency['USD'], 6000);
    expect(report.totalConfirmedSettlementsMinor, 200000);

    final csv = ReportService.buildCsv(
      summary: report,
      groupsById: {for (final g in snap.groups) g.groupId: g},
      usersById: snap.usersById,
    );
    expect(csv, contains('Original Currency'));
    expect(csv, contains('Converted Currency'));
    expect(csv, contains('USD'));
    expect(csv, contains('INR'));
  });

  test('TC-15: Account deletion anonymizes user details and terminates session', () async {
    final user = await repo.register(
      fullName: 'Delete Me',
      email: 'delete@example.com',
      passwordOrOtp: 'pass1234',
      upiId: 'deleteme@okicici',
    );
    await repo.deleteAccount(userId: user.userId, reason: 'Privacy request');

    final snap = await repo.loadSnapshot();
    expect(snap.currentUser, isNull);
    final stored = snap.usersById[user.userId]!;
    expect(stored.accountStatus, AccountStatus.deletionRequested);
    expect(stored.email, isNull);
    expect(stored.upiId, isNull);
    expect(stored.fullName, 'Deleted User');
  });

  test('Cold-start SharedPreferences seed, persist, and re-hydrate roundtrip', () async {
    SharedPreferences.setMockInitialValues({});
    final persistedRepo = LocalEasySplitRepository(persistToPrefs: true);
    await persistedRepo.initialize();
    await persistedRepo.login(
      identifier: 'aarav@easysplit.demo',
      passwordOrOtp: '123456',
    );
    final firstSnap = await persistedRepo.loadSnapshot();
    expect(firstSnap.currentUser?.userId, 'user_aarav');
    expect(firstSnap.groups.length, 3);

    // Simulate cold restart reading back persisted JSON from SharedPreferences
    final secondRepo = LocalEasySplitRepository(persistToPrefs: true);
    await secondRepo.initialize();
    final secondSnap = await secondRepo.loadSnapshot();
    expect(secondSnap.currentUser?.userId, 'user_aarav');
    expect(secondSnap.groups.length, 3);
    expect(secondSnap.expensesByGroup['grp_goa_trip']?.length, 3);
  });
}
