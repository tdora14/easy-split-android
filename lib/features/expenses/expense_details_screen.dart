import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import 'add_expense_screen.dart';

/// S-09: Expense details screen showing shares, conversion metadata, receipt,
/// audit history, and authorized edit / void actions (SRS FR-03, FR-14, TC-05).
class ExpenseDetailsScreen extends ConsumerWidget {
  const ExpenseDetailsScreen({
    super.key,
    required this.groupId,
    required this.expenseId,
  });

  final String groupId;
  final String expenseId;

  Future<void> _confirmVoid(
    BuildContext context,
    WidgetRef ref,
    ExpenseRecord expense,
  ) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Void Expense?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Voiding excludes this expense from group balances while preserving the full audit history (SRS FR-14).',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason (optional)',
                hintText: 'Duplicate entry / cancelled order',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: EasySplitTheme.owedRed,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Void Expense'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(easySplitProvider.notifier).voidExpense(
            groupId: expense.groupId,
            expenseId: expense.expenseId,
            reason: reasonCtrl.text.trim().isEmpty
                ? null
                : reasonCtrl.text.trim(),
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Expense voided. Balances recalculated & audit saved.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(easySplitProvider);
    final list = state.expensesByGroup[groupId] ?? const [];
    final matches = list.where((e) => e.expenseId == expenseId).toList();
    if (matches.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Expense Details')),
        body: const Center(child: Text('Expense not found.')),
      );
    }

    final expense = matches.first;
    final currentUid = state.currentUser?.userId ?? '';
    final members = state.membersByGroup[groupId] ?? const [];
    final isAdmin = members.any(
      (m) => m.userId == currentUid && m.role == GroupRole.admin,
    );
    final canModify =
        !expense.isVoided && (expense.createdBy == currentUid || isAdmin);
    final logs = (state.auditLogsByGroup[groupId] ?? const [])
        .where((l) => l.entityId == expense.expenseId)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Expense Details'),
        actions: [
          if (canModify) ...[
            IconButton(
              tooltip: 'Edit expense',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AddExpenseScreen(
                    initialGroupId: groupId,
                    existingExpense: expense,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Void expense',
              icon: const Icon(Icons.block_rounded, color: EasySplitTheme.owedRed),
              onPressed: () => _confirmVoid(context, ref, expense),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          expense.description,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(
                          expense.isVoided ? 'VOIDED' : 'ACTIVE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: expense.isVoided
                                ? EasySplitTheme.owedRed
                                : EasySplitTheme.receivableGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    SupportedCurrencies.formatMinor(
                      expense.totalAmountMinor,
                      expense.currencyCode,
                      includeCode: true,
                    ),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: EasySplitTheme.brandPrimary,
                    ),
                  ),
                  if (expense.conversionSnapshot != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Converted: ${SupportedCurrencies.formatMinor(expense.conversionSnapshot!.convertedTotalMinor, expense.conversionSnapshot!.baseCurrency, includeCode: true)} '
                        '(1 ${expense.currencyCode} = ${expense.conversionSnapshot!.conversionRate} ${expense.conversionSnapshot!.baseCurrency} • '
                        '${DateFormat('dd MMM yyyy').format(expense.conversionSnapshot!.rateEffectiveAt)} • ${expense.conversionSnapshot!.rateSource})',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ),
                  ],
                  const Divider(height: 22),
                  _InfoRow('Paid by', state.displayName(expense.paidBy)),
                  _InfoRow('Category', expense.category),
                  _InfoRow('Split method', expense.splitType.name.toUpperCase()),
                  _InfoRow(
                    'Date',
                    DateFormat('dd MMM yyyy').format(expense.expenseDate),
                  ),
                  _InfoRow('Created by', state.shortName(expense.createdBy)),
                  if (expense.notes != null && expense.notes!.isNotEmpty)
                    _InfoRow('Notes', expense.notes!),
                  if (expense.receiptUrl != null)
                    _InfoRow('Receipt', expense.receiptUrl!.split('/').last),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Participant Shares',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: expense.splits
                  .map(
                    (s) => ListTile(
                      title: Text(state.displayName(s.userId)),
                      subtitle: s.percentage != null
                          ? Text('${s.percentage!.toStringAsFixed(2)}%')
                          : (s.shares != null ? Text('${s.shares} share(s)') : null),
                      trailing: Text(
                        SupportedCurrencies.formatMinor(
                          s.shareAmountMinor,
                          expense.currencyCode,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Audit History',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (logs.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No edits or voids recorded for this expense.'),
              ),
            )
          else
            ...logs.map(
              (l) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: Text(l.action.toUpperCase()),
                  subtitle: Text(
                    'By ${state.shortName(l.actorUserId)} • ${DateFormat('dd MMM yyyy, HH:mm').format(l.createdAt)}',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
