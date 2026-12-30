import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services/report_service.dart';
import '../../state/app_providers.dart';
import '../ads/non_obstructive_banner_ad.dart';

/// S-13: Reports & analytics screen with period/group/category/currency filters,
/// original vs converted currency clarity, visual breakdown bars, and CSV export
/// (SRS FR-12, §9, TC-14).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ReportPeriod _period = ReportPeriod.all;
  String? _groupIdFilter;
  String? _categoryFilter;
  String? _currencyFilter;
  String? _displayCurrency;

  Future<void> _exportCsv(ReportSummary summary) async {
    final state = ref.read(easySplitProvider);
    final groupsById = {for (final g in state.groups) g.groupId: g};
    try {
      await ReportService.exportAndShareCsv(
        summary: summary,
        groupsById: groupsById,
        usersById: state.usersById,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export preview ready (share unavailable): $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final reportCurrency =
        _displayCurrency ?? state.currentUser?.defaultCurrency ?? 'INR';

    final summary = ReportService.generate(
      reportCurrency: reportCurrency,
      groups: state.groups,
      expenses: state.allExpenses,
      settlements: state.allSettlements,
      period: _period,
      groupIdFilter: _groupIdFilter,
      categoryFilter: _categoryFilter,
      currencyFilter: _currencyFilter,
    );

    final sortedCategories = summary.spendByCategoryMinor.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sortedGroups = summary.spendByGroupMinor.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports & Analytics'),
        actions: [
          IconButton(
            tooltip: 'Export CSV',
            onPressed: summary.filteredExpenses.isEmpty
                ? null
                : () => _exportCsv(summary),
            icon: const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          // Period selector (Daily, Weekly, Monthly, Annual, All)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<ReportPeriod>(
              segments: const [
                ButtonSegment(value: ReportPeriod.daily, label: Text('Daily')),
                ButtonSegment(value: ReportPeriod.weekly, label: Text('Weekly')),
                ButtonSegment(value: ReportPeriod.monthly, label: Text('Monthly')),
                ButtonSegment(value: ReportPeriod.annual, label: Text('Annual')),
                ButtonSegment(value: ReportPeriod.all, label: Text('All')),
              ],
              selected: {_period},
              onSelectionChanged: (s) => setState(() => _period = s.first),
            ),
          ),
          const SizedBox(height: 12),

          // Filters row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DropdownButton<String?>(
                value: _groupIdFilter,
                hint: const Text('All Groups'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All Groups')),
                  ...state.groups.map(
                    (g) => DropdownMenuItem(
                      value: g.groupId,
                      child: Text(g.groupName),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _groupIdFilter = v),
              ),
              DropdownButton<String?>(
                value: _categoryFilter,
                hint: const Text('All Categories'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('All Categories'),
                  ),
                  ...ExpenseCategory.defaults.map(
                    (c) => DropdownMenuItem(value: c, child: Text(c)),
                  ),
                ],
                onChanged: (v) => setState(() => _categoryFilter = v),
              ),
              DropdownButton<String>(
                value: reportCurrency,
                items: SupportedCurrencies.all.keys
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text('Display: $c'),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _displayCurrency = v),
              ),
              DropdownButton<String?>(
                value: _currencyFilter,
                hint: const Text('Source Currency'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Any Currency'),
                  ),
                  ...SupportedCurrencies.all.keys.map(
                    (c) => DropdownMenuItem(
                      value: c,
                      child: Text('Only $c'),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _currencyFilter = v),
              ),
            ],
          ),

          const SizedBox(height: 14),
          // Reconciled Totals Card (clearly labeling Original vs Converted totals per FR-12 & TC-14)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Converted Total Spending ($reportCurrency)',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    SupportedCurrencies.formatMinor(
                      summary.totalConvertedSpendMinor,
                      reportCurrency,
                      includeCode: true,
                    ),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: EasySplitTheme.brandPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${summary.filteredExpenses.length} active expense(s) • Confirmed settlements: '
                    '${SupportedCurrencies.formatMinor(summary.totalConfirmedSettlementsMinor, reportCurrency)}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                  ),
                  if (summary.originalTotalsByCurrency.isNotEmpty) ...[
                    const Divider(height: 20),
                    const Text(
                      'Original-Currency Totals (Before Conversion)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: summary.originalTotalsByCurrency.entries
                          .map(
                            (e) => Chip(
                              label: Text(
                                SupportedCurrencies.formatMinor(
                                  e.value,
                                  e.key,
                                  includeCode: true,
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          const Text(
            'Spending by Category',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (sortedCategories.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No expenses for the selected filters.'),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: sortedCategories.map((entry) {
                    final ratio = summary.totalConvertedSpendMinor > 0
                        ? entry.value / summary.totalConvertedSpendMinor
                        : 0.0;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                entry.key,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              Text(
                                '${SupportedCurrencies.formatMinor(entry.value, reportCurrency)} (${(ratio * 100).toStringAsFixed(0)}%)',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: ratio.clamp(0.0, 1.0),
                              minHeight: 8,
                              backgroundColor: const Color(0xFFE2E8F0),
                              color: EasySplitTheme.brandPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),

          if (sortedGroups.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Spending by Group',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: sortedGroups
                    .map(
                      (e) => ListTile(
                        title: Text(
                          e.key,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        trailing: Text(
                          SupportedCurrencies.formatMinor(
                            e.value,
                            reportCurrency,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],

          if (summary.paidByMemberMinor.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Member Paid vs Allocated Share',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: {
                  ...summary.paidByMemberMinor.keys,
                  ...summary.shareByMemberMinor.keys,
                }.map((uid) {
                  final paid = summary.paidByMemberMinor[uid] ?? 0;
                  final share = summary.shareByMemberMinor[uid] ?? 0;
                  return ListTile(
                    title: Text(
                      state.displayName(uid),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'Paid: ${SupportedCurrencies.formatMinor(paid, reportCurrency)} • Share: ${SupportedCurrencies.formatMinor(share, reportCurrency)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: BalanceBadge(
                      amountMinor: paid - share,
                      formattedAmount: SupportedCurrencies.formatMinor(
                        (paid - share).abs(),
                        reportCurrency,
                      ),
                      compact: true,
                    ),
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: summary.filteredExpenses.isEmpty
                ? null
                : () => _exportCsv(summary),
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Export Filtered Report as CSV'),
          ),
          const SizedBox(height: 16),
          const NonObstructiveBannerAd(placementLabel: 'Reports'),
        ],
      ),
    );
  }
}
