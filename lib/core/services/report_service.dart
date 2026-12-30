import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../ledger/balance_engine.dart';
import '../ledger/currency_converter.dart';
import '../models/models.dart';

enum ReportPeriod { daily, weekly, monthly, annual, all }

class ReportSummary {
  const ReportSummary({
    required this.reportCurrency,
    required this.totalConvertedSpendMinor,
    required this.originalTotalsByCurrency,
    required this.spendByCategoryMinor,
    required this.spendByGroupMinor,
    required this.paidByMemberMinor,
    required this.shareByMemberMinor,
    required this.filteredExpenses,
    required this.filteredSettlements,
    required this.totalConfirmedSettlementsMinor,
  });

  final String reportCurrency;
  final int totalConvertedSpendMinor;
  /// Original-currency totals before conversion (SRS FR-12 & TC-14).
  final Map<String, int> originalTotalsByCurrency;
  final Map<String, int> spendByCategoryMinor;
  final Map<String, int> spendByGroupMinor;
  final Map<String, int> paidByMemberMinor;
  final Map<String, int> shareByMemberMinor;
  final List<ExpenseRecord> filteredExpenses;
  final List<SettlementRecord> filteredSettlements;
  final int totalConfirmedSettlementsMinor;
}

/// Reports, analytics and CSV export engine (SRS FR-12 & TC-14).
class ReportService {
  static DateTime? startDateForPeriod(ReportPeriod period, {DateTime? now}) {
    final current = now ?? DateTime.now();
    switch (period) {
      case ReportPeriod.daily:
        return DateTime(current.year, current.month, current.day);
      case ReportPeriod.weekly:
        return current.subtract(const Duration(days: 7));
      case ReportPeriod.monthly:
        return DateTime(current.year, current.month, 1);
      case ReportPeriod.annual:
        return DateTime(current.year, 1, 1);
      case ReportPeriod.all:
        return null;
    }
  }

  static ReportSummary generate({
    required String reportCurrency,
    required List<ExpenseGroup> groups,
    required List<ExpenseRecord> expenses,
    required List<SettlementRecord> settlements,
    ReportPeriod period = ReportPeriod.all,
    DateTime? customStart,
    DateTime? customEnd,
    String? groupIdFilter,
    String? categoryFilter,
    String? currencyFilter,
    DateTime? now,
  }) {
    final effectiveStart = customStart ?? startDateForPeriod(period, now: now);
    final effectiveEnd = customEnd;
    final groupById = {for (final g in groups) g.groupId: g};

    final filteredExpenses = expenses.where((e) {
      if (e.status != ExpenseStatus.active) return false;
      if (groupIdFilter != null && e.groupId != groupIdFilter) return false;
      if (categoryFilter != null && e.category != categoryFilter) return false;
      if (currencyFilter != null && e.currencyCode != currencyFilter) {
        return false;
      }
      if (effectiveStart != null && e.expenseDate.isBefore(effectiveStart)) {
        return false;
      }
      if (effectiveEnd != null && e.expenseDate.isAfter(effectiveEnd)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.expenseDate.compareTo(a.expenseDate));

    final filteredSettlements = settlements.where((s) {
      if (groupIdFilter != null && s.groupId != groupIdFilter) return false;
      if (currencyFilter != null && s.currencyCode != currencyFilter) {
        return false;
      }
      if (effectiveStart != null && s.createdAt.isBefore(effectiveStart)) {
        return false;
      }
      if (effectiveEnd != null && s.createdAt.isAfter(effectiveEnd)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    var totalConvertedSpend = 0;
    final originalTotalsByCurrency = <String, int>{};
    final spendByCategory = <String, int>{};
    final spendByGroup = <String, int>{};
    final paidByMember = <String, int>{};
    final shareByMember = <String, int>{};

    for (final e in filteredExpenses) {
      originalTotalsByCurrency[e.currencyCode] =
          (originalTotalsByCurrency[e.currencyCode] ?? 0) + e.totalAmountMinor;

      final converted = _convertExpenseToReportCurrency(e, reportCurrency);
      totalConvertedSpend += converted;
      spendByCategory[e.category] = (spendByCategory[e.category] ?? 0) + converted;
      final groupName = groupById[e.groupId]?.groupName ?? e.groupId;
      spendByGroup[groupName] = (spendByGroup[groupName] ?? 0) + converted;
      paidByMember[e.paidBy] = (paidByMember[e.paidBy] ?? 0) + converted;

      // Distribute converted shares proportionally.
      if (e.totalAmountMinor > 0 && e.splits.isNotEmpty) {
        final ledger = BalanceEngine.computeGroupLedger(
          groupId: e.groupId,
          baseCurrency: e.currencyCode,
          memberIds: const [],
          expenses: [e],
          settlements: const [],
        );
        for (final entry in ledger.memberBalances.entries) {
          final memberOrigShare = entry.value.totalShareMinor;
          final memberConvShare = e.currencyCode == reportCurrency
              ? memberOrigShare
              : (converted * memberOrigShare / e.totalAmountMinor).round();
          shareByMember[entry.key] =
              (shareByMember[entry.key] ?? 0) + memberConvShare;
        }
      }
    }

    var totalConfirmedSettlements = 0;
    for (final s in filteredSettlements) {
      if (s.paymentStatus != PaymentStatus.confirmed) continue;
      if (s.currencyCode == reportCurrency) {
        totalConfirmedSettlements += s.amountMinor;
      } else if (s.targetCurrencyCode == reportCurrency &&
          s.targetAmountMinor != null) {
        totalConfirmedSettlements += s.targetAmountMinor!;
      } else {
        final rate = CurrencyConverter.getRate(
          fromCurrency: s.currencyCode,
          toCurrency: reportCurrency,
        );
        totalConfirmedSettlements += CurrencyConverter.convertMinor(
          amountMinor: s.amountMinor,
          fromCurrency: s.currencyCode,
          toCurrency: reportCurrency,
          rate: rate.conversionRate,
        );
      }
    }

    return ReportSummary(
      reportCurrency: reportCurrency,
      totalConvertedSpendMinor: totalConvertedSpend,
      originalTotalsByCurrency: originalTotalsByCurrency,
      spendByCategoryMinor: spendByCategory,
      spendByGroupMinor: spendByGroup,
      paidByMemberMinor: paidByMember,
      shareByMemberMinor: shareByMember,
      filteredExpenses: filteredExpenses,
      filteredSettlements: filteredSettlements,
      totalConfirmedSettlementsMinor: totalConfirmedSettlements,
    );
  }

  static int _convertExpenseToReportCurrency(
    ExpenseRecord e,
    String reportCurrency,
  ) {
    if (e.currencyCode.toUpperCase() == reportCurrency.toUpperCase()) {
      return e.totalAmountMinor;
    }
    if (e.conversionSnapshot != null &&
        e.conversionSnapshot!.baseCurrency.toUpperCase() ==
            reportCurrency.toUpperCase()) {
      return e.conversionSnapshot!.convertedTotalMinor;
    }
    final rate = CurrencyConverter.getRate(
      fromCurrency: e.currencyCode,
      toCurrency: reportCurrency,
    );
    return CurrencyConverter.convertMinor(
      amountMinor: e.totalAmountMinor,
      fromCurrency: e.currencyCode,
      toCurrency: reportCurrency,
      rate: rate.conversionRate,
    );
  }

  /// Generates a user-readable CSV export clearly labeling original & converted
  /// currencies (SRS FR-12 & TC-14).
  static String buildCsv({
    required ReportSummary summary,
    required Map<String, ExpenseGroup> groupsById,
    required Map<String, UserProfile> usersById,
  }) {
    final df = DateFormat('yyyy-MM-dd');
    final buf = StringBuffer();
    buf.writeln(
      'Date,Group,Description,Category,Paid By,Split Type,Original Currency,Original Amount,Converted Currency,Converted Amount,Exchange Rate,Rate Source',
    );
    for (final e in summary.filteredExpenses) {
      final groupName = _csvEscape(groupsById[e.groupId]?.groupName ?? e.groupId);
      final desc = _csvEscape(e.description);
      final cat = _csvEscape(e.category);
      final payer = _csvEscape(usersById[e.paidBy]?.fullName ?? e.paidBy);
      final origFmt = SupportedCurrencies.formatMinor(
        e.totalAmountMinor,
        e.currencyCode,
      );
      final convMinor = _convertExpenseToReportCurrency(e, summary.reportCurrency);
      final convFmt = SupportedCurrencies.formatMinor(
        convMinor,
        summary.reportCurrency,
      );
      final rateStr = e.conversionSnapshot?.conversionRate.toString() ?? '1.0';
      final source = _csvEscape(e.conversionSnapshot?.rateSource ?? 'Same currency');
      buf.writeln(
        '${df.format(e.expenseDate)},$groupName,$desc,$cat,$payer,${e.splitType.name},${e.currencyCode},${_csvEscape(origFmt)},${summary.reportCurrency},${_csvEscape(convFmt)},$rateStr,$source',
      );
    }
    return buf.toString();
  }

  static String _csvEscape(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  static Future<String> exportAndShareCsv({
    required ReportSummary summary,
    required Map<String, ExpenseGroup> groupsById,
    required Map<String, UserProfile> usersById,
  }) async {
    final csv = buildCsv(
      summary: summary,
      groupsById: groupsById,
      usersById: usersById,
    );
    final dir = await getTemporaryDirectory();
    final ts = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File('${dir.path}/easy_split_report_$ts.csv');
    await file.writeAsString(csv);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Easy Split Expense Report (${summary.reportCurrency})',
        text: 'Exported Easy Split report in ${summary.reportCurrency}.',
      ),
    );
    return file.path;
  }
}
