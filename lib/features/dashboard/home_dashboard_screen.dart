import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import '../ads/non_obstructive_banner_ad.dart';
import '../expenses/add_expense_screen.dart';
import '../expenses/expense_details_screen.dart';
import '../groups/create_edit_group_screen.dart';
import '../groups/group_details_screen.dart';
import '../notifications/notifications_screen.dart';

/// S-03: Home dashboard screen (SRS FR-05 & §9).
class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(easySplitProvider);
    final user = state.currentUser;
    if (user == null) return const SizedBox.shrink();

    final summary = state.overallSummary();
    final recentExpenses = state.allExpenses.take(6).toList();
    final pendingInvites = state.invitations
        .where(
          (i) =>
              i.status == InvitationStatus.pending &&
              ((user.email != null &&
                      i.inviteeIdentifier.toLowerCase() ==
                          user.email!.toLowerCase()) ||
                  (user.mobileNumber != null &&
                      i.inviteeIdentifier == user.mobileNumber)),
        )
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Easy Split'),
            Text(
              'Hello, ${user.fullName.split(' ').first}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const NotificationsScreen()),
            ),
            icon: Badge(
              isLabelVisible: state.unreadNotificationCount > 0,
              label: Text('${state.unreadNotificationCount}'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(easySplitProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            // Overall owed / owing summary card (FR-05)
            Card(
              color: EasySplitTheme.brandPrimary,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Overall Net Balance (${summary.currency})',
                          style: const TextStyle(
                            color: Color(0xFFCCFBF1),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            summary.netBalanceMinor > 0
                                ? 'Net Creditor'
                                : summary.netBalanceMinor < 0
                                    ? 'Net Debtor'
                                    : 'All Settled',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      SupportedCurrencies.formatMinor(
                        summary.netBalanceMinor,
                        summary.currency,
                        showSign: true,
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _SummaryMetric(
                            label: 'You are owed',
                            value: SupportedCurrencies.formatMinor(
                              summary.totalReceivableMinor,
                              summary.currency,
                            ),
                            icon: Icons.arrow_downward_rounded,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _SummaryMetric(
                            label: 'You owe',
                            value: SupportedCurrencies.formatMinor(
                              summary.totalOwedMinor,
                              summary.currency,
                            ),
                            icon: Icons.arrow_upward_rounded,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (pendingInvites.isNotEmpty) ...[
              const SizedBox(height: 14),
              ...pendingInvites.map(
                (inv) => Card(
                  color: const Color(0xFFFFFBEB),
                  child: ListTile(
                    leading: const Icon(
                      Icons.mail_outline,
                      color: EasySplitTheme.pendingAmber,
                    ),
                    title: const Text(
                      'Pending Group Invitation',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text('Invited by ${state.shortName(inv.invitedBy)}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => ref
                              .read(easySplitProvider.notifier)
                              .respondToInvitation(inv.invitationId, false),
                          child: const Text('Decline'),
                        ),
                        FilledButton(
                          onPressed: () => ref
                              .read(easySplitProvider.notifier)
                              .respondToInvitation(inv.invitationId, true),
                          child: const Text('Accept'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),
            // Quick actions
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: state.groups.isEmpty
                        ? () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const CreateEditGroupScreen(),
                            ),
                          )
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AddExpenseScreen(
                                initialGroupId: state.groups.first.groupId,
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Quick Add Expense'),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CreateEditGroupScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('New Group'),
                ),
              ],
            ),

            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Your Groups',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${state.groups.length} active',
                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (state.groups.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.groups_outlined,
                        size: 40,
                        color: Color(0xFF94A3B8),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'No groups yet',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Create a group for trips, flatmates, family, or office lunches.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                      ),
                    ],
                  ),
                ),
              )
            else
              ...state.groups.take(4).map((group) {
                final ledger = state.ledgerForGroup(group.groupId);
                final myBal =
                    ledger.memberBalances[user.userId]?.netBalanceMinor ?? 0;
                final memberCount = (state.membersByGroup[group.groupId] ?? const [])
                    .where((m) => m.status == MembershipStatus.active)
                    .length;

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      backgroundColor:
                          EasySplitTheme.brandPrimary.withValues(alpha: 0.12),
                      child: const Icon(
                        Icons.groups_rounded,
                        color: EasySplitTheme.brandPrimary,
                      ),
                    ),
                    title: Text(
                      group.groupName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${group.category} • $memberCount members • ${group.baseCurrency}',
                    ),
                    trailing: BalanceBadge(
                      amountMinor: myBal,
                      formattedAmount: SupportedCurrencies.formatMinor(
                        myBal.abs(),
                        group.baseCurrency,
                      ),
                      compact: true,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            GroupDetailsScreen(groupId: group.groupId),
                      ),
                    ),
                  ),
                );
              }),

            const SizedBox(height: 16),
            const Text(
              'Recent Activity',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (recentExpenses.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No expenses recorded yet. Tap "Quick Add Expense" to begin.',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ),
              )
            else
              ...recentExpenses.map((exp) {
                final group = state.groups.firstWhere(
                  (g) => g.groupId == exp.groupId,
                  orElse: () => ExpenseGroup(
                    groupId: exp.groupId,
                    groupName: 'Group',
                    category: 'Other',
                    createdBy: '',
                    createdAt: DateTime.now(),
                  ),
                );
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: exp.isVoided
                          ? const Color(0xFFE2E8F0)
                          : const Color(0xFFE0F2FE),
                      child: Icon(
                        exp.isVoided
                            ? Icons.block_rounded
                            : Icons.receipt_long_rounded,
                        color: exp.isVoided
                            ? const Color(0xFF64748B)
                            : EasySplitTheme.brandSecondary,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      exp.description,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: exp.isVoided
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    subtitle: Text(
                      '${group.groupName} • Paid by ${state.shortName(exp.paidBy)} • ${DateFormat.MMMd().format(exp.expenseDate)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          SupportedCurrencies.formatMinor(
                            exp.totalAmountMinor,
                            exp.currencyCode,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (exp.isVoided)
                          const Text(
                            'VOIDED',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: EasySplitTheme.owedRed,
                            ),
                          ),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ExpenseDetailsScreen(
                          groupId: exp.groupId,
                          expenseId: exp.expenseId,
                        ),
                      ),
                    ),
                  ),
                );
              }),

            const SizedBox(height: 16),
            // Compliant non-obstructive banner ad on Dashboard (SRS FR-13)
            const NonObstructiveBannerAd(placementLabel: 'Home Dashboard'),
          ],
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFFCCFBF1),
                    fontSize: 11,
                  ),
                ),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
