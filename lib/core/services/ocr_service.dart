import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../models/models.dart';

/// On-device ML Kit OCR + receipt text parser (SRS FR-10, §5.1, TC-10).
/// Extracted values are always marked `userConfirmed: false` so expenses
/// cannot be created silently without user review.
class ReceiptOcrService {
  /// Runs ML Kit Text Recognition on an image file path on Android.
  static Future<OcrExtractedData> recognizeFromImagePath(
    String imagePath, {
    String fallbackCurrency = 'INR',
  }) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final recognized = await recognizer.processImage(inputImage);
      return parseReceiptText(
        recognized.text,
        defaultCurrency: fallbackCurrency,
      );
    } finally {
      await recognizer.close();
    }
  }

  /// Parses raw OCR text into reviewable candidate fields.
  static OcrExtractedData parseReceiptText(
    String rawText, {
    String defaultCurrency = 'INR',
  }) {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      return OcrExtractedData(
        currencyCode: defaultCurrency,
        rawText: rawText,
        userConfirmed: false,
      );
    }

    final currency = _detectCurrency(rawText, defaultCurrency);
    final merchant = _extractMerchant(lines);
    final date = _extractDate(rawText);
    final taxMinor = _extractTaxMinor(lines, currency);
    final totalMinor = _extractTotalMinor(lines, currency);
    final lineItems = _extractLineItems(lines, currency);

    return OcrExtractedData(
      merchant: merchant,
      date: date,
      totalMinor: totalMinor,
      taxMinor: taxMinor,
      currencyCode: currency,
      lineItems: lineItems,
      rawText: rawText,
      userConfirmed: false, // SRS FR-10: Never silently confirmed.
    );
  }

  static String _detectCurrency(String text, String fallback) {
    if (text.contains('₹') || RegExp(r'\b(INR|RS\.?)\b', caseSensitive: false).hasMatch(text)) {
      return 'INR';
    }
    if (text.contains(r'$') || RegExp(r'\bUSD\b', caseSensitive: false).hasMatch(text)) {
      return 'USD';
    }
    if (text.contains('€') || RegExp(r'\bEUR\b', caseSensitive: false).hasMatch(text)) {
      return 'EUR';
    }
    if (text.contains('£') || RegExp(r'\bGBP\b', caseSensitive: false).hasMatch(text)) {
      return 'GBP';
    }
    return fallback;
  }

  static String? _extractMerchant(List<String> lines) {
    for (final line in lines.take(4)) {
      final lower = line.toLowerCase();
      if (lower.contains('tax invoice') ||
          lower.contains('receipt') ||
          lower.contains('gstin') ||
          RegExp(r'^\d+$').hasMatch(line)) {
        continue;
      }
      if (line.length >= 3) {
        return line;
      }
    }
    return lines.first;
  }

  static DateTime? _extractDate(String text) {
    // Matches YYYY-MM-DD or DD/MM/YYYY or DD-MM-YYYY
    final isoMatch = RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b').firstMatch(text);
    if (isoMatch != null) {
      final y = int.parse(isoMatch.group(1)!);
      final m = int.parse(isoMatch.group(2)!);
      final d = int.parse(isoMatch.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }

    final dmyMatch = RegExp(r'\b(\d{1,2})[-/](\d{1,2})[-/](20\d{2})\b').firstMatch(text);
    if (dmyMatch != null) {
      final d = int.parse(dmyMatch.group(1)!);
      final m = int.parse(dmyMatch.group(2)!);
      final y = int.parse(dmyMatch.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  static final RegExp _amountRegex = RegExp(r'(?:₹|\$|€|£|Rs\.?|INR)?\s*(\d{1,3}(?:,\d{2,3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)');

  static int? _extractAmountFromLine(String line, String currency) {
    final matches = _amountRegex.allMatches(line).toList();
    if (matches.isEmpty) return null;
    final raw = matches.last.group(1);
    if (raw == null) return null;
    try {
      return SupportedCurrencies.parseToMinor(raw, currency);
    } catch (_) {
      return null;
    }
  }

  static int? _extractTotalMinor(List<String> lines, String currency) {
    int? grandTotal;
    for (final line in lines.reversed) {
      final lower = line.toLowerCase();
      if (lower.contains('grand total') ||
          lower.contains('net payable') ||
          lower.contains('amount due') ||
          (lower.contains('total') && !lower.contains('sub'))) {
        final val = _extractAmountFromLine(line, currency);
        if (val != null && val > 0) {
          grandTotal = val;
          break;
        }
      }
    }
    if (grandTotal != null) return grandTotal;

    // Fallback to the largest money amount found on the receipt.
    int? maxAmount;
    for (final line in lines) {
      final val = _extractAmountFromLine(line, currency);
      if (val != null && (maxAmount == null || val > maxAmount)) {
        maxAmount = val;
      }
    }
    return maxAmount;
  }

  static int? _extractTaxMinor(List<String> lines, String currency) {
    var taxSum = 0;
    var found = false;
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.contains('gst') ||
          lower.contains('cgst') ||
          lower.contains('sgst') ||
          lower.contains('tax') ||
          lower.contains('vat')) {
        if (lower.contains('gstin') || lower.contains('tax invoice')) continue;
        final val = _extractAmountFromLine(line, currency);
        if (val != null && val > 0) {
          taxSum += val;
          found = true;
        }
      }
    }
    return found ? taxSum : null;
  }

  static List<ReceiptLineItem> _extractLineItems(
    List<String> lines,
    String currency,
  ) {
    final items = <ReceiptLineItem>[];
    final skipKeywords = [
      'total',
      'subtotal',
      'sub total',
      'tax',
      'gst',
      'cgst',
      'sgst',
      'vat',
      'discount',
      'round',
      'invoice',
      'date',
      'cash',
      'upi',
      'change',
    ];

    for (final line in lines) {
      final lower = line.toLowerCase();
      if (skipKeywords.any((k) => lower.contains(k))) continue;
      final match = RegExp(
        r'^([A-Za-z][A-Za-z0-9 &\-/]{2,40})\s+(?:₹|\$|€|£|Rs\.?)?\s*(\d{1,3}(?:,\d{2,3})*(?:\.\d{1,2})?)$',
      ).firstMatch(line);
      if (match != null) {
        final name = match.group(1)!.trim();
        final amountStr = match.group(2)!;
        try {
          final minor = SupportedCurrencies.parseToMinor(amountStr, currency);
          if (minor > 0) {
            items.add(ReceiptLineItem(name: name, amountMinor: minor));
          }
        } catch (_) {
          // Ignore malformed candidate line.
        }
      }
    }
    return items;
  }
}
