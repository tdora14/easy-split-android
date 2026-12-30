import '../models/models.dart';

/// Per-member financial summary in a group's base currency (SRS FR-05 & §7.1).
class MemberBalanceSummary {
  const MemberBalanceSummary({
    required this.userId,
    required this.currencyCode,
    required this.totalPaidMinor,
    required this.totalShareMinor,
    required this.confirmedSettlementsSentMinor,
    required this.confirmedSettlementsReceivedMinor,
    required this.netBalanceMinor,
  });

  final String userId;
  final String currencyCode;
  final int totalPaidMinor;
  final int totalShareMinor;
  final int confirmedSettlementsSentMinor;
  final int confirmedSettlementsReceivedMinor;

  /// Positive = net creditor (receivable); negative = net debtor (owed); 0 = settled.
  final int netBalanceMinor;

  int get amountReceivableMinor => netBalanceMinor > 0 ? netBalanceMinor : 0;
  int get amountOwedMinor => netBalanceMinor < 0 ? -netBalanceMinor : 0;
}

class GroupLedgerResult {
  const GroupLedgerResult({
    required this.groupId,
    required this.baseCurrency,
    required this.memberBalances,
    required this.suggestedTransfers,
    required this.totalGroupSpendMinor,
  });

  final String groupId;
  final String baseCurrency;
  final Map<String, MemberBalanceSummary> memberBalances;
  final List<SuggestedTransfer> suggestedTransfers;
  final int totalGroupSpendMinor;
}

/// Authoritative balance and settlement suggestion engine (SRS §7.1, §7.4, §7.5, §7.6).
class BalanceEngine {
  /// Calculates each member's net balance in [baseCurrency] using ONLY:
  /// - `active` expenses (voided expenses are excluded while preserved in audit logs)
  /// - `confirmed` settlements (pending/rejected/reversed settlements do not alter balances)
  ///
  /// Balance invariant (reconciled with SRS §7.5 worked example):
  /// `netBalance = totalPaid - totalAllocatedShares + confirmedSettlementsSent - confirmedSettlementsReceived`
  /// When debtor B (-1000) sends ₹1000 to creditor A (+2000), B moves to 0 and A moves to +1000.
  static GroupLedgerResult computeGroupLedger({
    required String groupId,
    required String baseCurrency,
    required List<String> memberIds,
    required List<ExpenseRecord> expenses,
    required List<SettlementRecord> settlements,
  }) {
    final allUsers = <String>{...memberIds};
    for (final e in expenses) {
      if (e.status != ExpenseStatus.active) continue;
      allUsers.add(e.paidBy);
      for (final s in e.splits) {
        allUsers.add(s.userId);
      }
    }
    for (final st in settlements) {
      if (st.paymentStatus != PaymentStatus.confirmed) continue;
      allUsers.add(st.paidBy);
      allUsers.add(st.paidTo);
    }

    final paidByUser = <String, int>{for (final u in allUsers) u: 0};
    final shareByUser = <String, int>{for (final u in allUsers) u: 0};
    final sentByUser = <String, int>{for (final u in allUsers) u: 0};
    final receivedByUser = <String, int>{for (final u in allUsers) u: 0};

    var totalGroupSpendMinor = 0;

    for (final expense in expenses) {
      if (expense.status != ExpenseStatus.active) continue;

      final convertedTotal = _expenseAmountInBaseCurrency(
        expense: expense,
        baseCurrency: baseCurrency,
      );
      totalGroupSpendMinor += convertedTotal;
      paidByUser[expense.paidBy] =
          (paidByUser[expense.paidBy] ?? 0) + convertedTotal;

      // Convert participant shares into baseCurrency while preserving exact sum.
      final convertedSplits = _convertSplitsToBaseCurrency(
        expense: expense,
        convertedTotalMinor: convertedTotal,
        baseCurrency: baseCurrency,
      );
      for (final entry in convertedSplits.entries) {
        shareByUser[entry.key] = (shareByUser[entry.key] ?? 0) + entry.value;
      }
    }

    for (final settlement in settlements) {
      if (settlement.paymentStatus != PaymentStatus.confirmed) continue;

      final amountInBase = _settlementAmountInBaseCurrency(
        settlement: settlement,
        baseCurrency: baseCurrency,
      );
      sentByUser[settlement.paidBy] =
          (sentByUser[settlement.paidBy] ?? 0) + amountInBase;
      receivedByUser[settlement.paidTo] =
          (receivedByUser[settlement.paidTo] ?? 0) + amountInBase;
    }

    final summaries = <String, MemberBalanceSummary>{};
    final netMap = <String, int>{};

    final sortedUsers = allUsers.toList()..sort();
    for (final uid in sortedUsers) {
      final paid = paidByUser[uid] ?? 0;
      final share = shareByUser[uid] ?? 0;
      final sent = sentByUser[uid] ?? 0;
      final received = receivedByUser[uid] ?? 0;
      final net = paid - share + sent - received;
      netMap[uid] = net;
      summaries[uid] = MemberBalanceSummary(
        userId: uid,
        currencyCode: baseCurrency,
        totalPaidMinor: paid,
        totalShareMinor: share,
        confirmedSettlementsSentMinor: sent,
        confirmedSettlementsReceivedMinor: received,
        netBalanceMinor: net,
      );
    }

    final suggestions = computeSuggestedTransfers(
      netBalancesMinor: netMap,
      currencyCode: baseCurrency,
    );

    return GroupLedgerResult(
      groupId: groupId,
      baseCurrency: baseCurrency,
      memberBalances: summaries,
      suggestedTransfers: suggestions,
      totalGroupSpendMinor: totalGroupSpendMinor,
    );
  }

  /// SRS §7.4 greedy largest-debtor to largest-creditor settlement algorithm
  /// with deterministic userId tie-breaker.
  static List<SuggestedTransfer> computeSuggestedTransfers({
    required Map<String, int> netBalancesMinor,
    required String currencyCode,
  }) {
    final debtors = <_BalanceNode>[];
    final creditors = <_BalanceNode>[];

    for (final entry in netBalancesMinor.entries) {
      if (entry.value < 0) {
        debtors.add(_BalanceNode(entry.key, -entry.value));
      } else if (entry.value > 0) {
        creditors.add(_BalanceNode(entry.key, entry.value));
      }
    }

    int compareNodes(_BalanceNode a, _BalanceNode b) {
      final amountCmp = b.amountMinor.compareTo(a.amountMinor);
      if (amountCmp != 0) return amountCmp;
      return a.userId.compareTo(b.userId);
    }

    final transfers = <SuggestedTransfer>[];

    while (debtors.isNotEmpty && creditors.isNotEmpty) {
      debtors.sort(compareNodes);
      creditors.sort(compareNodes);

      final debtor = debtors.first;
      final creditor = creditors.first;
      final transferAmount = debtor.amountMinor < creditor.amountMinor
          ? debtor.amountMinor
          : creditor.amountMinor;

      if (transferAmount <= 0) break;

      transfers.add(
        SuggestedTransfer(
          fromUserId: debtor.userId,
          toUserId: creditor.userId,
          amountMinor: transferAmount,
          currencyCode: currencyCode,
        ),
      );

      debtor.amountMinor -= transferAmount;
      creditor.amountMinor -= transferAmount;

      if (debtor.amountMinor == 0) debtors.removeAt(0);
      if (creditor.amountMinor == 0) creditors.removeAt(0);
    }

    return transfers;
  }

  static int _expenseAmountInBaseCurrency({
    required ExpenseRecord expense,
    required String baseCurrency,
  }) {
    if (expense.currencyCode.toUpperCase() == baseCurrency.toUpperCase()) {
      return expense.totalAmountMinor;
    }
    final snapshot = expense.conversionSnapshot;
    if (snapshot != null &&
        snapshot.baseCurrency.toUpperCase() == baseCurrency.toUpperCase()) {
      return snapshot.convertedTotalMinor;
    }
    throw StateError(
      'Missing recorded conversion rate for expense ${expense.expenseId} '
      '(${expense.currencyCode} -> $baseCurrency). SRS §7.6 forbids adding '
      'different currencies without a recorded rate.',
    );
  }

  static Map<String, int> _convertSplitsToBaseCurrency({
    required ExpenseRecord expense,
    required int convertedTotalMinor,
    required String baseCurrency,
  }) {
    if (expense.currencyCode.toUpperCase() == baseCurrency.toUpperCase()) {
      final map = <String, int>{};
      for (final s in expense.splits) {
        map[s.userId] = (map[s.userId] ?? 0) + s.shareAmountMinor;
      }
      return map;
    }

    // Proportional conversion preserving exact sum == convertedTotalMinor.
    final totalOriginal = expense.totalAmountMinor;
    if (totalOriginal <= 0 || expense.splits.isEmpty) return const {};

    final sortedSplits = List<ExpenseSplit>.from(expense.splits)
      ..sort((a, b) => a.userId.compareTo(b.userId));

    final baseMap = <String, int>{};
    final remMap = <String, int>{};
    var allocated = 0;

    for (final s in sortedSplits) {
      final num = convertedTotalMinor * s.shareAmountMinor;
      final floorVal = num ~/ totalOriginal;
      final remVal = num % totalOriginal;
      baseMap[s.userId] = (baseMap[s.userId] ?? 0) + floorVal;
      remMap[s.userId] = remVal;
      allocated += floorVal;
    }

    final remainder = convertedTotalMinor - allocated;
    final ranked = sortedSplits.map((s) => s.userId).toList()
      ..sort((a, b) {
        final cmp = (remMap[b] ?? 0).compareTo(remMap[a] ?? 0);
        if (cmp != 0) return cmp;
        return a.compareTo(b);
      });

    for (var i = 0; i < remainder; i++) {
      final uid = ranked[i];
      baseMap[uid] = (baseMap[uid] ?? 0) + 1;
    }
    return baseMap;
  }

  static int _settlementAmountInBaseCurrency({
    required SettlementRecord settlement,
    required String baseCurrency,
  }) {
    if (settlement.currencyCode.toUpperCase() == baseCurrency.toUpperCase()) {
      return settlement.amountMinor;
    }
    if (settlement.targetCurrencyCode?.toUpperCase() ==
            baseCurrency.toUpperCase() &&
        settlement.targetAmountMinor != null) {
      return settlement.targetAmountMinor!;
    }
    throw StateError(
      'Missing cross-currency conversion on settlement ${settlement.settlementId} '
      '(${settlement.currencyCode} -> $baseCurrency).',
    );
  }
}

class _BalanceNode {
  _BalanceNode(this.userId, this.amountMinor);
  final String userId;
  int amountMinor;
}
