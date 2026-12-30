import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/data/easy_split_repository.dart';
import '../core/data/firebase_easy_split_repository.dart';
import '../core/data/local_easy_split_repository.dart';
import '../core/ledger/balance_engine.dart';
import '../core/ledger/currency_converter.dart';
import '../core/models/models.dart';

/// Provider for the active repository (defaults to LocalEasySplitRepository so
/// the Android APK works immediately offline/demo without Firebase keys;
/// switches to FirebaseEasySplitRepository automatically when Firebase is initialized).
final repositoryProvider = Provider<EasySplitRepository>((ref) {
  if (FirebaseEasySplitRepository.isFirebaseAvailable) {
    return FirebaseEasySplitRepository();
  }
  return LocalEasySplitRepository();
});

class EasySplitState {
  const EasySplitState({
    this.initialized = false,
    this.isLoading = false,
    this.errorMessage,
    this.backendLabel = 'Local Offline Mode (Demo Ready)',
    this.currentUser,
    this.usersById = const {},
    this.groups = const [],
    this.membersByGroup = const {},
    this.invitations = const [],
    this.expensesByGroup = const {},
    this.settlementsByGroup = const {},
    this.auditLogsByGroup = const {},
    this.notifications = const [],
    this.exchangeRates = const [],
    this.ocrJobs = const [],
  });

  final bool initialized;
  final bool isLoading;
  final String? errorMessage;
  final String backendLabel;
  final UserProfile? currentUser;
  final Map<String, UserProfile> usersById;
  final List<ExpenseGroup> groups;
  final Map<String, List<GroupMember>> membersByGroup;
  final List<GroupInvitation> invitations;
  final Map<String, List<ExpenseRecord>> expensesByGroup;
  final Map<String, List<SettlementRecord>> settlementsByGroup;
  final Map<String, List<AuditLogEntry>> auditLogsByGroup;
  final List<AppNotification> notifications;
  final List<ExchangeRateRecord> exchangeRates;
  final List<ReceiptOcrJob> ocrJobs;

  bool get isAuthenticated => currentUser != null;

  int get unreadNotificationCount =>
      notifications.where((n) => !n.isRead).length;

  List<ExpenseRecord> get allExpenses =>
      expensesByGroup.values.expand((e) => e).toList()
        ..sort((a, b) => b.expenseDate.compareTo(a.expenseDate));

  List<SettlementRecord> get allSettlements =>
      settlementsByGroup.values.expand((s) => s).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  String displayName(String userId) {
    if (currentUser != null && userId == currentUser!.userId) {
      return '${currentUser!.fullName} (You)';
    }
    return usersById[userId]?.fullName ?? userId;
  }

  String shortName(String userId) {
    return usersById[userId]?.fullName ?? userId;
  }

  GroupLedgerResult ledgerForGroup(String groupId) {
    final group = groups.firstWhere(
      (g) => g.groupId == groupId,
      orElse: () => ExpenseGroup(
        groupId: groupId,
        groupName: 'Group',
        category: 'Other',
        createdBy: '',
        baseCurrency: 'INR',
        createdAt: DateTime.now(),
      ),
    );
    final members = (membersByGroup[groupId] ?? const [])
        .where((m) => m.status == MembershipStatus.active)
        .map((m) => m.userId)
        .toList();
    return BalanceEngine.computeGroupLedger(
      groupId: groupId,
      baseCurrency: group.baseCurrency,
      memberIds: members,
      expenses: expensesByGroup[groupId] ?? const [],
      settlements: settlementsByGroup[groupId] ?? const [],
    );
  }

  /// Overall owed/owing summary across all authorized groups in user's default currency.
  ({int totalReceivableMinor, int totalOwedMinor, int netBalanceMinor, String currency})
  overallSummary() {
    final user = currentUser;
    if (user == null) {
      return (
        totalReceivableMinor: 0,
        totalOwedMinor: 0,
        netBalanceMinor: 0,
        currency: 'INR',
      );
    }
    final target = user.defaultCurrency;
    var receivable = 0;
    var owed = 0;

    for (final group in groups) {
      final ledger = ledgerForGroup(group.groupId);
      final bal = ledger.memberBalances[user.userId]?.netBalanceMinor ?? 0;
      final convertedBal = group.baseCurrency == target
          ? bal
          : CurrencyConverter.convertMinor(
              amountMinor: bal,
              fromCurrency: group.baseCurrency,
              toCurrency: target,
              rate: CurrencyConverter.getRate(
                fromCurrency: group.baseCurrency,
                toCurrency: target,
                customRates: exchangeRates,
              ).conversionRate,
            );
      if (convertedBal > 0) {
        receivable += convertedBal;
      } else if (convertedBal < 0) {
        owed += -convertedBal;
      }
    }

    return (
      totalReceivableMinor: receivable,
      totalOwedMinor: owed,
      netBalanceMinor: receivable - owed,
      currency: target,
    );
  }

  EasySplitState copyWith({
    bool? initialized,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    String? backendLabel,
    UserProfile? currentUser,
    bool clearCurrentUser = false,
    Map<String, UserProfile>? usersById,
    List<ExpenseGroup>? groups,
    Map<String, List<GroupMember>>? membersByGroup,
    List<GroupInvitation>? invitations,
    Map<String, List<ExpenseRecord>>? expensesByGroup,
    Map<String, List<SettlementRecord>>? settlementsByGroup,
    Map<String, List<AuditLogEntry>>? auditLogsByGroup,
    List<AppNotification>? notifications,
    List<ExchangeRateRecord>? exchangeRates,
    List<ReceiptOcrJob>? ocrJobs,
  }) {
    return EasySplitState(
      initialized: initialized ?? this.initialized,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      backendLabel: backendLabel ?? this.backendLabel,
      currentUser: clearCurrentUser ? null : (currentUser ?? this.currentUser),
      usersById: usersById ?? this.usersById,
      groups: groups ?? this.groups,
      membersByGroup: membersByGroup ?? this.membersByGroup,
      invitations: invitations ?? this.invitations,
      expensesByGroup: expensesByGroup ?? this.expensesByGroup,
      settlementsByGroup: settlementsByGroup ?? this.settlementsByGroup,
      auditLogsByGroup: auditLogsByGroup ?? this.auditLogsByGroup,
      notifications: notifications ?? this.notifications,
      exchangeRates: exchangeRates ?? this.exchangeRates,
      ocrJobs: ocrJobs ?? this.ocrJobs,
    );
  }
}

class EasySplitController extends Notifier<EasySplitState> {
  EasySplitRepository get _repo => ref.read(repositoryProvider);

  @override
  EasySplitState build() {
    return const EasySplitState();
  }

  Future<void> bootstrap() async {
    if (state.initialized) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.initialize();
      await refresh();
      state = state.copyWith(
        initialized: true,
        isLoading: false,
        backendLabel: _repo.backendLabel,
      );
    } catch (e) {
      state = state.copyWith(
        initialized: true,
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> refresh() async {
    final snap = await _repo.loadSnapshot();
    state = state.copyWith(
      currentUser: snap.currentUser,
      clearCurrentUser: snap.currentUser == null,
      usersById: snap.usersById,
      groups: snap.groups,
      membersByGroup: snap.membersByGroup,
      invitations: snap.invitations,
      expensesByGroup: snap.expensesByGroup,
      settlementsByGroup: snap.settlementsByGroup,
      auditLogsByGroup: snap.auditLogsByGroup,
      notifications: snap.notifications,
      exchangeRates: snap.exchangeRates,
      ocrJobs: snap.ocrJobs,
      backendLabel: _repo.backendLabel,
      clearError: true,
    );
  }

  Future<void> register({
    required String fullName,
    String? email,
    String? mobileNumber,
    required String passwordOrOtp,
    String defaultCurrency = 'INR',
    String? upiId,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.register(
        fullName: fullName,
        email: email,
        mobileNumber: mobileNumber,
        passwordOrOtp: passwordOrOtp,
        defaultCurrency: defaultCurrency,
        upiId: upiId,
      );
      await refresh();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> login({
    required String identifier,
    required String passwordOrOtp,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.login(identifier: identifier, passwordOrOtp: passwordOrOtp);
      await refresh();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> quickDemoLogin() =>
      login(identifier: 'aarav@easysplit.demo', passwordOrOtp: '123456');

  Future<void> logout() async {
    await _repo.logout();
    await refresh();
  }

  Future<String> requestAccountRecovery(String identifier) =>
      _repo.requestAccountRecovery(identifier);

  Future<void> updateProfile(UserProfile updated) async {
    await _repo.updateProfile(updated);
    await refresh();
  }

  Future<void> deleteAccount(String reason) async {
    final uid = state.currentUser?.userId;
    if (uid == null) return;
    await _repo.deleteAccount(userId: uid, reason: reason);
    await refresh();
  }

  Future<ExpenseGroup> createGroup({
    required String groupName,
    String? description,
    required String category,
    required String baseCurrency,
    List<String> inviteeIdentifiers = const [],
  }) async {
    final uid = state.currentUser!.userId;
    final group = await _repo.createGroup(
      actorUserId: uid,
      groupName: groupName,
      description: description,
      category: category,
      baseCurrency: baseCurrency,
      inviteeIdentifiers: inviteeIdentifiers,
    );
    await refresh();
    return group;
  }

  Future<ExpenseGroup> updateGroup(ExpenseGroup updatedGroup) async {
    final uid = state.currentUser!.userId;
    final result = await _repo.updateGroup(
      actorUserId: uid,
      updatedGroup: updatedGroup,
    );
    await refresh();
    return result;
  }

  Future<void> archiveGroup(String groupId) async {
    final uid = state.currentUser!.userId;
    await _repo.archiveGroup(actorUserId: uid, groupId: groupId);
    await refresh();
  }

  Future<GroupInvitation> inviteMember({
    required String groupId,
    required String inviteeIdentifier,
    String? inviteeName,
  }) async {
    final uid = state.currentUser!.userId;
    final inv = await _repo.inviteMember(
      actorUserId: uid,
      groupId: groupId,
      inviteeIdentifier: inviteeIdentifier,
      inviteeName: inviteeName,
    );
    await refresh();
    return inv;
  }

  Future<void> respondToInvitation(String invitationId, bool accept) async {
    final uid = state.currentUser!.userId;
    await _repo.respondToInvitation(
      actorUserId: uid,
      invitationId: invitationId,
      accept: accept,
    );
    await refresh();
  }

  Future<void> updateMemberRole({
    required String groupId,
    required String targetUserId,
    required GroupRole newRole,
  }) async {
    final uid = state.currentUser!.userId;
    await _repo.updateMemberRole(
      actorUserId: uid,
      groupId: groupId,
      targetUserId: targetUserId,
      newRole: newRole,
    );
    await refresh();
  }

  Future<void> removeMember({
    required String groupId,
    required String targetUserId,
  }) async {
    final uid = state.currentUser!.userId;
    await _repo.removeMember(
      actorUserId: uid,
      groupId: groupId,
      targetUserId: targetUserId,
    );
    await refresh();
  }

  Future<ExpenseRecord> createExpense({
    required String groupId,
    required String description,
    required int totalAmountMinor,
    required String currencyCode,
    required String paidBy,
    required String category,
    required SplitType splitType,
    required DateTime expenseDate,
    required List<String> participantIds,
    Map<String, int>? exactMinorByUser,
    Map<String, double>? percentageByUser,
    Map<String, double>? sharesByUser,
    String? receiptUrl,
    String? notes,
  }) async {
    final uid = state.currentUser!.userId;
    final expense = await _repo.createExpense(
      actorUserId: uid,
      groupId: groupId,
      description: description,
      totalAmountMinor: totalAmountMinor,
      currencyCode: currencyCode,
      paidBy: paidBy,
      category: category,
      splitType: splitType,
      expenseDate: expenseDate,
      participantIds: participantIds,
      exactMinorByUser: exactMinorByUser,
      percentageByUser: percentageByUser,
      sharesByUser: sharesByUser,
      receiptUrl: receiptUrl,
      notes: notes,
    );
    await refresh();
    return expense;
  }

  Future<ExpenseRecord> updateExpense({
    required String expenseId,
    required String groupId,
    required String description,
    required int totalAmountMinor,
    required String currencyCode,
    required String paidBy,
    required String category,
    required SplitType splitType,
    required DateTime expenseDate,
    required List<String> participantIds,
    Map<String, int>? exactMinorByUser,
    Map<String, double>? percentageByUser,
    Map<String, double>? sharesByUser,
    String? receiptUrl,
    String? notes,
  }) async {
    final uid = state.currentUser!.userId;
    final expense = await _repo.updateExpense(
      actorUserId: uid,
      expenseId: expenseId,
      groupId: groupId,
      description: description,
      totalAmountMinor: totalAmountMinor,
      currencyCode: currencyCode,
      paidBy: paidBy,
      category: category,
      splitType: splitType,
      expenseDate: expenseDate,
      participantIds: participantIds,
      exactMinorByUser: exactMinorByUser,
      percentageByUser: percentageByUser,
      sharesByUser: sharesByUser,
      receiptUrl: receiptUrl,
      notes: notes,
    );
    await refresh();
    return expense;
  }

  Future<ExpenseRecord> voidExpense({
    required String groupId,
    required String expenseId,
    String? reason,
  }) async {
    final uid = state.currentUser!.userId;
    final res = await _repo.voidExpense(
      actorUserId: uid,
      groupId: groupId,
      expenseId: expenseId,
      reason: reason,
    );
    await refresh();
    return res;
  }

  Future<SettlementRecord> recordSettlement({
    required String groupId,
    required String paidBy,
    required String paidTo,
    required int amountMinor,
    required String currencyCode,
    required PaymentMode paymentMode,
    required String idempotencyKey,
    String? transactionReference,
    String? note,
    String? recipientUpiId,
    bool confirmImmediately = false,
  }) async {
    final uid = state.currentUser!.userId;
    final res = await _repo.recordSettlement(
      actorUserId: uid,
      groupId: groupId,
      paidBy: paidBy,
      paidTo: paidTo,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      paymentMode: paymentMode,
      idempotencyKey: idempotencyKey,
      transactionReference: transactionReference,
      note: note,
      recipientUpiId: recipientUpiId,
      confirmImmediately: confirmImmediately,
    );
    await refresh();
    return res;
  }

  Future<SettlementRecord> updateSettlementStatus({
    required String groupId,
    required String settlementId,
    required PaymentStatus newStatus,
    String? transactionReference,
    String? note,
  }) async {
    final uid = state.currentUser!.userId;
    final res = await _repo.updateSettlementStatus(
      actorUserId: uid,
      groupId: groupId,
      settlementId: settlementId,
      newStatus: newStatus,
      transactionReference: transactionReference,
      note: note,
    );
    await refresh();
    return res;
  }

  Future<AppNotification> sendPaymentReminder({
    required String groupId,
    required String recipientUserId,
    required int owedAmountMinor,
    required String currencyCode,
  }) async {
    final uid = state.currentUser!.userId;
    final res = await _repo.sendPaymentReminder(
      actorUserId: uid,
      groupId: groupId,
      recipientUserId: recipientUserId,
      owedAmountMinor: owedAmountMinor,
      currencyCode: currencyCode,
    );
    await refresh();
    return res;
  }

  Future<void> markNotificationRead(String notificationId) async {
    await _repo.markNotificationRead(notificationId);
    await refresh();
  }

  Future<void> markAllNotificationsRead() async {
    final uid = state.currentUser?.userId;
    if (uid == null) return;
    await _repo.markAllNotificationsRead(uid);
    await refresh();
  }

  Future<void> saveOcrJob(ReceiptOcrJob job) async {
    await _repo.saveOcrJob(job);
    await refresh();
  }

  Future<void> resetDemoData() async {
    await _repo.resetDemoData();
    await refresh();
  }
}

final easySplitProvider = NotifierProvider<EasySplitController, EasySplitState>(
  EasySplitController.new,
);
