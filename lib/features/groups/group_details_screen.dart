import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import '../expenses/add_expense_screen.dart';
import '../expenses/expense_details_screen.dart';
import '../settlements/balances_settle_screen.dart';
import 'create_edit_group_screen.dart';

/// S-06: Group details screen with header, member management, search/filters,
/// expenses, balances, audit feed, and Add Expense / Settle Up CTAs (SRS §9).
class GroupDetailsScreen extends ConsumerStatefulWidget {
  const GroupDetailsScreen({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends ConsumerState<GroupDetailsScreen> {
  String _search = '';
  String? _categoryFilter;

  Future<void> _inviteDialog(ExpenseGroup group) async {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Invite Member'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: idCtrl,
              decoration: const InputDecoration(
                labelText: 'Email or Mobile Number *',
                hintText: 'friend@example.com',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(easySplitProvider.notifier).inviteMember(
                      groupId: group.groupId,
                      inviteeIdentifier: idCtrl.text,
                      inviteeName: nameCtrl.text.trim().isEmpty
                          ? null
                          : nameCtrl.text.trim(),
                    );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Invitation sent and tracked.')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              }
            },
            child: const Text('Send Invite'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmArchive(ExpenseGroup group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Archive Group?'),
        content: const Text(
          'Archiving locks new expenses while preserving all financial history and audit trails (SRS FR-02).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Archive Group'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(easySplitProvider.notifier).archiveGroup(group.groupId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Group archived safely.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final groupMatches =
        state.groups.where((g) => g.groupId == widget.groupId).toList();
    if (groupMatches.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Group')),
        body: const Center(
          child: Text('Access denied or group not found.'),
        ),
      );
    }

    final group = groupMatches.first;
    final currentUserId = state.currentUser?.userId ?? '';
    final members = (state.membersByGroup[group.groupId] ?? const [])
        .where((m) => m.status == MembershipStatus.active)
        .toList();
    final isAdmin = members.any(
      (m) => m.userId == currentUserId && m.role == GroupRole.admin,
    );
    final ledger = state.ledgerForGroup(group.groupId);
    final myBal = ledger.memberBalances[currentUserId]?.netBalanceMinor ?? 0;

    final expenses = (state.expensesByGroup[group.groupId] ?? const []).where((e) {
      if (_categoryFilter != null && e.category != _categoryFilter) return false;
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return e.description.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q) ||
          state.shortName(e.paidBy).toLowerCase().contains(q);
    }).toList();

    final groupInvites = state.invitations
        .where((i) => i.groupId == group.groupId)
        .toList();
    final auditLogs = state.auditLogsByGroup[group.groupId] ?? const [];

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(group.groupName),
              Text(
                '${group.category} • ${group.baseCurrency} • ${members.length} members',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          actions: [
            if (isAdmin)
              PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            CreateEditGroupScreen(existingGroup: group),
                      ),
                    );
                  } else if (value == 'invite') {
                    _inviteDialog(group);
                  } else if (value == 'archive') {
                    _confirmArchive(group);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'invite', child: Text('Invite Member')),
                  const PopupMenuItem(value: 'edit', child: Text('Edit Group Settings')),
                  if (group.status == GroupStatus.active)
                    const PopupMenuItem(value: 'archive', child: Text('Archive Group')),
                ],
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Expenses'),
              Tab(text: 'Members'),
              Tab(text: 'Activity'),
            ],
          ),
        ),
        body: Column(
          children: [
            // Persistent group summary + primary action header
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Total Group Spend',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                          Text(
                            SupportedCurrencies.formatMinor(
                              ledger.totalGroupSpendMinor,
                              group.baseCurrency,
                            ),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      BalanceBadge(
                        amountMinor: myBal,
                        formattedAmount: SupportedCurrencies.formatMinor(
                          myBal.abs(),
                          group.baseCurrency,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: group.status == GroupStatus.archived
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => AddExpenseScreen(
                                      initialGroupId: group.groupId,
                                    ),
                                  ),
                                ),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add Expense'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  BalancesSettleScreen(groupId: group.groupId),
                            ),
                          ),
                          icon: const Icon(Icons.handshake_outlined),
                          label: const Text('Balances & Settle'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: TabBarView(
                children: [
                  // Tab 1: Expenses with search & category filter (FR-03)
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: 'Search expenses or payer...',
                                prefixIcon: Icon(Icons.search),
                                isDense: true,
                              ),
                              onChanged: (v) => setState(() => _search = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          PopupMenuButton<String?>(
                            tooltip: 'Filter by category',
                            icon: Icon(
                              Icons.filter_list_rounded,
                              color: _categoryFilter != null
                                  ? EasySplitTheme.brandPrimary
                                  : null,
                            ),
                            onSelected: (v) =>
                                setState(() => _categoryFilter = v),
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: null,
                                child: Text('All Categories'),
                              ),
                              ...ExpenseCategory.defaults.map(
                                (c) => PopupMenuItem(value: c, child: Text(c)),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (_categoryFilter != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: InputChip(
                            label: Text('Category: $_categoryFilter'),
                            onDeleted: () =>
                                setState(() => _categoryFilter = null),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (expenses.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(
                              child: Text(
                                'No expenses match your filters.',
                                style: TextStyle(color: Color(0xFF64748B)),
                              ),
                            ),
                          ),
                        )
                      else
                        ...expenses.map((e) {
                          final mySplit = e.splits
                              .where((s) => s.userId == currentUserId)
                              .fold<int>(0, (acc, s) => acc + s.shareAmountMinor);
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: e.isVoided
                                    ? const Color(0xFFE2E8F0)
                                    : EasySplitTheme.brandPrimary
                                        .withValues(alpha: 0.12),
                                child: Icon(
                                  e.isVoided
                                      ? Icons.block_rounded
                                      : Icons.receipt_long_rounded,
                                  color: e.isVoided
                                      ? const Color(0xFF64748B)
                                      : EasySplitTheme.brandPrimary,
                                ),
                              ),
                              title: Text(
                                e.description,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  decoration: e.isVoided
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text(
                                'Paid by ${state.shortName(e.paidBy)} • ${e.category} • ${DateFormat.MMMd().format(e.expenseDate)}'
                                '${e.conversionSnapshot != null ? ' • Conv: ${SupportedCurrencies.formatMinor(e.conversionSnapshot!.convertedTotalMinor, e.conversionSnapshot!.baseCurrency)}' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    SupportedCurrencies.formatMinor(
                                      e.totalAmountMinor,
                                      e.currencyCode,
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    e.isVoided
                                        ? 'VOIDED'
                                        : 'Your share ${SupportedCurrencies.formatMinor(mySplit, e.currencyCode)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: e.isVoided
                                          ? EasySplitTheme.owedRed
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ExpenseDetailsScreen(
                                    groupId: group.groupId,
                                    expenseId: e.expenseId,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),

                  // Tab 2: Members & invitations
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (isAdmin)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: OutlinedButton.icon(
                            onPressed: () => _inviteDialog(group),
                            icon: const Icon(Icons.person_add_alt_1_outlined),
                            label: const Text('Invite New Member'),
                          ),
                        ),
                      ...members.map((m) {
                        final user = state.usersById[m.userId];
                        final bal =
                            ledger.memberBalances[m.userId]?.netBalanceMinor ?? 0;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: EasySplitTheme.brandPrimary,
                              foregroundColor: Colors.white,
                              child: Text(user?.initials ?? '?'),
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    state.displayName(m.userId),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (m.role == GroupRole.admin) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: EasySplitTheme.brandPrimary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'Admin',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: EasySplitTheme.brandPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text(
                              user?.upiId != null
                                  ? 'UPI: ${user!.upiId}'
                                  : (user?.email ?? 'Active member'),
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: BalanceBadge(
                              amountMinor: bal,
                              formattedAmount: SupportedCurrencies.formatMinor(
                                bal.abs(),
                                group.baseCurrency,
                              ),
                              compact: true,
                            ),
                          ),
                        );
                      }),
                      if (groupInvites.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'Invitations',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...groupInvites.map(
                          (inv) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(Icons.mail_outline),
                              title: Text(inv.inviteeName ?? inv.inviteeIdentifier),
                              subtitle: Text(
                                '${inv.inviteeIdentifier} • Status: ${inv.status.name.toUpperCase()}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Tab 3: Audit history (SRS FR-14)
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (auditLogs.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Text('No audit events recorded yet.'),
                          ),
                        )
                      else
                        ...auditLogs.map(
                          (log) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(Icons.history_rounded),
                              title: Text(
                                '${log.entityType.toUpperCase()} • ${log.action.replaceAll('_', ' ')}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                'By ${state.shortName(log.actorUserId)} • ${DateFormat('dd MMM yyyy, HH:mm').format(log.createdAt)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
