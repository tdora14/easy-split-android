import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';

class UpiHandoffResult {
  const UpiHandoffResult({
    required this.launched,
    required this.uri,
    required this.resultingStatus,
    this.errorMessage,
  });

  final bool launched;
  final Uri uri;
  /// SRS FR-07 & §10: Always remains [PaymentStatus.pending] on hand-off.
  final PaymentStatus resultingStatus;
  final String? errorMessage;
}

/// Android UPI intent/deep-link hand-off service (SRS FR-07, §10, TC-09).
/// Never stores UPI PINs or credentials and never marks a transfer confirmed
/// solely because a UPI app launched or returned.
class UpiService {
  static final RegExp _upiRegex = RegExp(r'^[a-zA-Z0-9._-]{2,256}@[a-zA-Z]{2,64}$');

  static bool isValidUpiId(String? upiId) {
    if (upiId == null) return false;
    return _upiRegex.hasMatch(upiId.trim());
  }

  /// Builds a compliant NPCI `upi://pay` URI with exact 2-decimal INR amount.
  static Uri buildUpiUri({
    required String payeeVpa,
    required String payeeName,
    required int amountMinor,
    required String transactionRef,
    String note = 'Easy Split settlement',
    String currency = 'INR',
  }) {
    if (!isValidUpiId(payeeVpa)) {
      throw ArgumentError('Invalid recipient UPI ID: $payeeVpa');
    }
    if (amountMinor <= 0) {
      throw ArgumentError('Payment amount must be greater than zero');
    }
    if (currency.toUpperCase() != 'INR') {
      throw ArgumentError('UPI hand-off supports INR payments only');
    }

    final major = amountMinor ~/ 100;
    final minor = amountMinor % 100;
    final formattedAmount = '$major.${minor.toString().padLeft(2, '0')}';

    return Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: {
        'pa': payeeVpa.trim(),
        'pn': payeeName.trim(),
        'am': formattedAmount,
        'cu': 'INR',
        'tn': note.trim().isEmpty ? 'Easy Split settlement' : note.trim(),
        'tr': transactionRef,
      },
    );
  }

  /// Hands off to an installed UPI app on Android.
  /// Always returns [PaymentStatus.pending] regardless of launch outcome.
  static Future<UpiHandoffResult> launchUpiApp({
    required String payeeVpa,
    required String payeeName,
    required int amountMinor,
    required String transactionRef,
    String note = 'Easy Split settlement',
    Future<bool> Function(Uri uri)? launcher,
  }) async {
    final uri = buildUpiUri(
      payeeVpa: payeeVpa,
      payeeName: payeeName,
      amountMinor: amountMinor,
      transactionRef: transactionRef,
      note: note,
    );

    try {
      final launched = launcher != null
          ? await launcher(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);

      return UpiHandoffResult(
        launched: launched,
        uri: uri,
        resultingStatus: PaymentStatus.pending,
        errorMessage: launched
            ? null
            : 'No compatible UPI application was found on this device. You can still record a manual payment.',
      );
    } catch (e) {
      return UpiHandoffResult(
        launched: false,
        uri: uri,
        resultingStatus: PaymentStatus.pending,
        errorMessage: 'Unable to open UPI application: $e',
      );
    }
  }
}
