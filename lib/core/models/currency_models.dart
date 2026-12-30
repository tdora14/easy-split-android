import 'package:intl/intl.dart';

/// ISO 4217 currency descriptor using integer minor units (e.g. paise for INR).
class CurrencySpec {
  const CurrencySpec({
    required this.code,
    required this.symbol,
    required this.name,
    this.minorDigits = 2,
  });

  final String code;
  final String symbol;
  final String name;
  final int minorDigits;

  int get minorFactor {
    var factor = 1;
    for (var i = 0; i < minorDigits; i++) {
      factor *= 10;
    }
    return factor;
  }
}

class SupportedCurrencies {
  static const Map<String, CurrencySpec> all = {
    'INR': CurrencySpec(code: 'INR', symbol: '₹', name: 'Indian Rupee'),
    'USD': CurrencySpec(code: 'USD', symbol: r'$', name: 'US Dollar'),
    'EUR': CurrencySpec(code: 'EUR', symbol: '€', name: 'Euro'),
    'GBP': CurrencySpec(code: 'GBP', symbol: '£', name: 'British Pound'),
    'AED': CurrencySpec(code: 'AED', symbol: 'د.إ', name: 'UAE Dirham'),
    'SGD': CurrencySpec(code: 'SGD', symbol: r'S$', name: 'Singapore Dollar'),
    'JPY': CurrencySpec(
      code: 'JPY',
      symbol: '¥',
      name: 'Japanese Yen',
      minorDigits: 0,
    ),
  };

  static CurrencySpec of(String code) {
    final upper = code.toUpperCase();
    return all[upper] ?? CurrencySpec(code: upper, symbol: '$upper ', name: upper);
  }

  /// Parses a decimal string like "1000.50" into exact integer minor units.
  /// Avoids binary floating-point precision errors (SRS §6 & §7.7).
  static int parseToMinor(String raw, String currencyCode) {
    final cleaned = raw.trim().replaceAll(',', '').replaceAll(' ', '');
    if (cleaned.isEmpty) {
      throw const FormatException('Amount cannot be empty');
    }
    final spec = of(currencyCode);
    final negative = cleaned.startsWith('-');
    final unsigned = negative ? cleaned.substring(1) : cleaned;
    final parts = unsigned.split('.');
    if (parts.length > 2) {
      throw FormatException('Invalid amount format: $raw');
    }
    final wholeStr = parts[0].isEmpty ? '0' : parts[0];
    final whole = int.parse(wholeStr);

    if (spec.minorDigits == 0) {
      if (parts.length == 2 && parts[1].replaceAll('0', '').isNotEmpty) {
        throw FormatException('${spec.code} does not use decimal subunits');
      }
      return negative ? -whole : whole;
    }

    var fracStr = parts.length == 2 ? parts[1] : '';
    if (fracStr.length > spec.minorDigits) {
      // Round half-up strictly on digits rather than IEEE 754 float.
      final kept = fracStr.substring(0, spec.minorDigits);
      final nextDigit = int.parse(fracStr[spec.minorDigits]);
      var fracVal = int.parse(kept);
      var total = whole * spec.minorFactor + fracVal;
      if (nextDigit >= 5) {
        total += 1;
      }
      return negative ? -total : total;
    }
    fracStr = fracStr.padRight(spec.minorDigits, '0');
    final fracVal = int.parse(fracStr);
    final total = whole * spec.minorFactor + fracVal;
    return negative ? -total : total;
  }

  /// Formats integer minor units as human-readable currency, e.g. ₹1,000.00.
  static String formatMinor(
    int amountMinor,
    String currencyCode, {
    bool showSign = false,
    bool includeCode = false,
  }) {
    final spec = of(currencyCode);
    final isNegative = amountMinor < 0;
    final absMinor = amountMinor.abs();
    final major = absMinor ~/ spec.minorFactor;
    final minor = absMinor % spec.minorFactor;

    final locale = spec.code == 'INR' ? 'en_IN' : 'en_US';
    final intFmt = NumberFormat.decimalPattern(locale);
    final wholeFormatted = intFmt.format(major);

    final numPart = spec.minorDigits == 0
        ? wholeFormatted
        : '$wholeFormatted.${minor.toString().padLeft(spec.minorDigits, '0')}';

    final signPrefix = isNegative
        ? '−'
        : (showSign && amountMinor > 0 ? '+' : '');
    final codeSuffix = includeCode ? ' ${spec.code}' : '';
    return '$signPrefix${spec.symbol}$numPart$codeSuffix';
  }
}

/// SRS §6 exchangeRates table.
class ExchangeRateRecord {
  const ExchangeRateRecord({
    required this.rateId,
    required this.baseCurrency,
    required this.targetCurrency,
    required this.conversionRate,
    required this.effectiveAt,
    required this.source,
  });

  final String rateId;
  final String baseCurrency;
  final String targetCurrency;
  final double conversionRate;
  final DateTime effectiveAt;
  final String source;

  Map<String, dynamic> toJson() => {
    'rateId': rateId,
    'baseCurrency': baseCurrency,
    'targetCurrency': targetCurrency,
    'conversionRate': conversionRate,
    'effectiveAt': effectiveAt.toIso8601String(),
    'source': source,
  };

  factory ExchangeRateRecord.fromJson(Map<String, dynamic> json) {
    return ExchangeRateRecord(
      rateId: json['rateId'] as String,
      baseCurrency: json['baseCurrency'] as String,
      targetCurrency: json['targetCurrency'] as String,
      conversionRate: (json['conversionRate'] as num).toDouble(),
      effectiveAt: DateTime.parse(json['effectiveAt'] as String),
      source: json['source'] as String,
    );
  }
}
