import 'package:uuid/uuid.dart';
import '../models/models.dart';

/// Multi-currency conversion engine (SRS FR-11, §7.6, TC-11).
/// Uses explicit, auditable conversion rates and never silently revalues
/// historical expenses.
class CurrencyConverter {
  static const _uuid = Uuid();

  /// Reference rates relative to 1 INR (used as offline/seeded baseline;
  /// production syncs from an approved exchange-rate provider via Cloud Functions).
  static const Map<String, double> _inrPerUnit = {
    'INR': 1.0,
    'USD': 84.50,
    'EUR': 91.20,
    'GBP': 107.40,
    'AED': 23.00,
    'SGD': 63.10,
    'JPY': 0.56,
  };

  /// Returns an auditable [ExchangeRateRecord] converting [fromCurrency] to [toCurrency].
  static ExchangeRateRecord getRate({
    required String fromCurrency,
    required String toCurrency,
    List<ExchangeRateRecord> customRates = const [],
    DateTime? asOf,
  }) {
    final from = fromCurrency.toUpperCase();
    final to = toCurrency.toUpperCase();
    final now = asOf ?? DateTime.now().toUtc();

    if (from == to) {
      return ExchangeRateRecord(
        rateId: 'identity_${from}_$to',
        baseCurrency: from,
        targetCurrency: to,
        conversionRate: 1.0,
        effectiveAt: now,
        source: 'identity',
      );
    }

    // Prefer most recent custom rate if stored.
    final direct = customRates
        .where((r) => r.baseCurrency == from && r.targetCurrency == to)
        .toList()
      ..sort((a, b) => b.effectiveAt.compareTo(a.effectiveAt));
    if (direct.isNotEmpty) {
      return direct.first;
    }

    final fromInr = _inrPerUnit[from];
    final toInr = _inrPerUnit[to];
    if (fromInr == null || toInr == null) {
      throw ArgumentError('Unsupported currency pair: $from -> $to');
    }

    final rate = fromInr / toInr;
    return ExchangeRateRecord(
      rateId: _uuid.v4(),
      baseCurrency: from,
      targetCurrency: to,
      conversionRate: double.parse(rate.toStringAsFixed(6)),
      effectiveAt: now,
      source: 'RBI/Reference Feed (Offline Snapshot)',
    );
  }

  /// Converts [amountMinor] from [fromCurrency] to [toCurrency] using [rate],
  /// accounting for differing minor-unit decimals (e.g. JPY 0 vs INR 2).
  static int convertMinor({
    required int amountMinor,
    required String fromCurrency,
    required String toCurrency,
    required double rate,
  }) {
    if (fromCurrency.toUpperCase() == toCurrency.toUpperCase()) {
      return amountMinor;
    }
    final fromSpec = SupportedCurrencies.of(fromCurrency);
    final toSpec = SupportedCurrencies.of(toCurrency);
    final majorAmount = amountMinor / fromSpec.minorFactor;
    final convertedMajor = majorAmount * rate;
    return (convertedMajor * toSpec.minorFactor).round();
  }

  /// Creates an immutable [CurrencyConversionSnapshot] to attach to an expense
  /// at creation time (SRS §7.6 & TC-11).
  static CurrencyConversionSnapshot buildExpenseSnapshot({
    required int originalAmountMinor,
    required String originalCurrency,
    required String groupBaseCurrency,
    ExchangeRateRecord? explicitRate,
    List<ExchangeRateRecord> customRates = const [],
  }) {
    final rateRecord = explicitRate ??
        getRate(
          fromCurrency: originalCurrency,
          toCurrency: groupBaseCurrency,
          customRates: customRates,
        );
    final convertedMinor = convertMinor(
      amountMinor: originalAmountMinor,
      fromCurrency: originalCurrency,
      toCurrency: groupBaseCurrency,
      rate: rateRecord.conversionRate,
    );
    return CurrencyConversionSnapshot(
      baseCurrency: groupBaseCurrency.toUpperCase(),
      conversionRate: rateRecord.conversionRate,
      convertedTotalMinor: convertedMinor,
      rateEffectiveAt: rateRecord.effectiveAt,
      rateSource: rateRecord.source,
    );
  }
}
