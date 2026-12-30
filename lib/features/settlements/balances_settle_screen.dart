import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import 'payment_confirmation_screen.dart';

/// S-10: Balances and settle-up screen (SRS FR-06, FR-08, FR-09, §9).
/// Intentionally ad-free so balance review and settlement actions are unobstructed (FR-13).
class BalancesSettleScreen extends ConsumerWidget {
  const BalancesSettleScreen({super.key, required this.groupId});

  final String groupId;

  Future<void> _sendReminder(
    BuildContext context,
    WidgetRef ref,
    SuggestedTransfer transfer,
  ) async {
    try {
      await ref.read(easySplitProvider.notifier).sendPaymentReminder(
            groupId: groupId,
            recipientUserId: transfer.fromUserId,
            owedAmountMinor: transfer.amountMinor,
            currencyCode: transfer.currencyCode,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Payment reminder sent within rate-limit rules.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _updateStatus(
    BuildContext context,
    WidgetRef ref,
    SettlementRecord settlement,
    PaymentStatus newStatus,
  ) async {
    try {
      await ref.read(easySplitProvider.notifier).updateSettlementStatus(
            groupId: groupId,
            settlementId: settlement.settlementId,
            newStatus: newStatus,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Settlement marked as ${newStatus.name.toUpperCase()}.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(easySplitProvider);
    final group = state.groups.firstWhere((g) => g.groupId == groupId);
    final ledger = state.ledgerForGroup(groupId);
    final settlements = state.settlementsByGroup[groupId] ?? const [];
    final currentUid = state.currentUser?.userId ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text('Balances • ${group.groupName}'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => PaymentConfirmationScreen(groupId: groupId),
              ),
            ),
            icon: const Icon(Icons.add_card_outlined, size: 18),
            label: const Text('Record'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Member Net Balances',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Calculated in ${group.baseCurrency} from active expenses & confirmed settlements only.',
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 10),
          ...ledger.memberBalances.values.map((mb) {
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            state.displayName(mb.userId),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        BalanceBadge(
                          amountMinor: mb.netBalanceMinor,
                          formattedAmount: SupportedCurrencies.formatMinor(
                            mb.netBalanceMinor.abs(),
                            group.baseCurrency,
                          ),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Paid: ${SupportedCurrencies.formatMinor(mb.totalPaidMinor, group.baseCurrency)}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                        ),
                        Text(
                          'Share: ${SupportedCurrencies.formatMinor(mb.totalShareMinor, group.baseCurrency)}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                        ),
                        if (mb.confirmedSettlementsSentMinor > 0)
                          Text(
                            'Settled sent: ${SupportedCurrencies.formatMinor(mb.confirmedSettlementsSentMinor, group.baseCurrency)}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                          ),
                        if (mb.confirmedSettlementsReceivedMinor > 0)
                          Text(
                            'Settled recd: ${SupportedCurrencies.formatMinor(mb.confirmedSettlementsReceivedMinor, group.baseCurrency)}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 18),
          const Text(
            'Suggested Settlement Routes',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (ledger.suggestedTransfers.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: EasySplitTheme.receivableGreen,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'All members in this group are completely settled up!',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...ledger.suggestedTransfers.map((t) {
              final formatted = SupportedCurrencies.formatMinor(
                t.amountMinor,
                t.currencyCode,
              );
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${state.shortName(t.fromUserId)}  →  ${state.shortName(t.toUserId)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Text(
                            formatted,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: EasySplitTheme.brandPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => PaymentConfirmationScreen(
                                    groupId: groupId,
                                    initialPaidBy: t.fromUserId,
                                    initialPaidTo: t.toUserId,
                                    initialAmountMinor: t.amountMinor,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.payments_outlined, size: 18),
                              label: const Text('Settle Up'),
                            ),
                          ),
                          if (t.fromUserId != currentUid) ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () => _sendReminder(context, ref, t),
                              icon: const Icon(
                                Icons.notifications_active_outlined,
                                size: 18,
                              ),
                              label: const Text('Remind'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),

          const SizedBox(height: 18),
          const Text(
            'Settlement Records',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (settlements.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No settlements recorded yet.',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
            )
          else
            ...settlements.map((s) {
              final statusColor = switch (s.paymentStatus) {
                PaymentStatus.confirmed => EasySplitTheme.receivableGreen,
                PaymentStatus.pending => EasySplitTheme.pendingAmber,
                PaymentStatus.rejected => EasySplitTheme.owedRed,
                PaymentStatus.reversed => EasySplitTheme.neutralSlate,
              };
              final canReview =
                  s.paidBy == currentUid || s.paidTo == currentUid;

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${state.shortName(s.paidBy)} paid ${state.shortName(s.paidTo)}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text(
                            SupportedCurrencies.formatMinor(
                              s.amountMinor,
                              s.currencyCode,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              s.paymentStatus.name.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ),
                          Text(
                            '${s.paymentMode.name.toUpperCase()} • ${DateFormat('dd MMM, HH:mm').format(s.createdAt)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          if (s.transactionReference != null)
                            Text(
                              'Ref: ${s.transactionReference}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF475569),
                              ),
                            ),
                        ],
                      ),
                      if (s.paymentStatus == PaymentStatus.pending && canReview) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: () => _updateStatus(
                                context,
                                ref,
                                s,
                                PaymentStatus.confirmed,
                              ),
                              child: const Text('Confirm Received'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => _updateStatus(
                                context,
                                ref,
                                s,
                                PaymentStatus.rejected,
                              ),
                              child: const Text('Reject'),
                            ),
                          ],
                        ),
                      ] else if (s.paymentStatus == PaymentStatus.confirmed &&
                          canReview) ...[
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => _updateStatus(
                              context,
                              ref,
                              s,
                              PaymentStatus.reversed,
                            ),
                            child: const Text('Reverse Settlement'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
