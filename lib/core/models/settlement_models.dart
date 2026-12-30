// SRS §6 settlements collection and §7.4 suggested transfers.

enum PaymentMode { cash, bank, upi, other }

enum PaymentStatus { pending, confirmed, rejected, reversed }

class SettlementRecord {
  const SettlementRecord({
    required this.settlementId,
    required this.groupId,
    required this.paidBy,
    required this.paidTo,
    required this.amountMinor,
    required this.currencyCode,
    required this.paymentMode,
    this.transactionReference,
    this.note,
    this.paymentStatus = PaymentStatus.pending,
    required this.idempotencyKey,
    required this.createdAt,
    this.confirmedAt,
    this.targetCurrencyCode,
    this.targetAmountMinor,
    this.conversionRate,
    this.rateEffectiveAt,
    this.recipientUpiId,
  });

  final String settlementId;
  final String groupId;
  final String paidBy;
  final String paidTo;
  final int amountMinor;
  final String currencyCode;
  final PaymentMode paymentMode;
  final String? transactionReference;
  final String? note;
  final PaymentStatus paymentStatus;
  final String idempotencyKey;
  final DateTime createdAt;
  final DateTime? confirmedAt;

  /// Cross-currency settlement metadata (SRS §7.6).
  final String? targetCurrencyCode;
  final int? targetAmountMinor;
  final double? conversionRate;
  final DateTime? rateEffectiveAt;
  final String? recipientUpiId;

  SettlementRecord copyWith({
    String? transactionReference,
    String? note,
    PaymentStatus? paymentStatus,
    DateTime? confirmedAt,
  }) {
    return SettlementRecord(
      settlementId: settlementId,
      groupId: groupId,
      paidBy: paidBy,
      paidTo: paidTo,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      paymentMode: paymentMode,
      transactionReference: transactionReference ?? this.transactionReference,
      note: note ?? this.note,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      idempotencyKey: idempotencyKey,
      createdAt: createdAt,
      confirmedAt: confirmedAt ?? this.confirmedAt,
      targetCurrencyCode: targetCurrencyCode,
      targetAmountMinor: targetAmountMinor,
      conversionRate: conversionRate,
      rateEffectiveAt: rateEffectiveAt,
      recipientUpiId: recipientUpiId,
    );
  }

  Map<String, dynamic> toJson() => {
    'settlementId': settlementId,
    'groupId': groupId,
    'paidBy': paidBy,
    'paidTo': paidTo,
    'amountMinor': amountMinor,
    'currencyCode': currencyCode,
    'paymentMode': paymentMode.name,
    'transactionReference': transactionReference,
    'note': note,
    'paymentStatus': paymentStatus.name,
    'idempotencyKey': idempotencyKey,
    'createdAt': createdAt.toIso8601String(),
    'confirmedAt': confirmedAt?.toIso8601String(),
    'targetCurrencyCode': targetCurrencyCode,
    'targetAmountMinor': targetAmountMinor,
    'conversionRate': conversionRate,
    'rateEffectiveAt': rateEffectiveAt?.toIso8601String(),
    'recipientUpiId': recipientUpiId,
  };

  factory SettlementRecord.fromJson(Map<String, dynamic> json) {
    return SettlementRecord(
      settlementId: json['settlementId'] as String,
      groupId: json['groupId'] as String,
      paidBy: json['paidBy'] as String,
      paidTo: json['paidTo'] as String,
      amountMinor: (json['amountMinor'] as num).toInt(),
      currencyCode: json['currencyCode'] as String,
      paymentMode: PaymentMode.values.firstWhere(
        (e) => e.name == json['paymentMode'],
        orElse: () => PaymentMode.cash,
      ),
      transactionReference: json['transactionReference'] as String?,
      note: json['note'] as String?,
      paymentStatus: PaymentStatus.values.firstWhere(
        (e) => e.name == json['paymentStatus'],
        orElse: () => PaymentStatus.pending,
      ),
      idempotencyKey: json['idempotencyKey'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      confirmedAt: json['confirmedAt'] != null
          ? DateTime.parse(json['confirmedAt'] as String)
          : null,
      targetCurrencyCode: json['targetCurrencyCode'] as String?,
      targetAmountMinor: (json['targetAmountMinor'] as num?)?.toInt(),
      conversionRate: (json['conversionRate'] as num?)?.toDouble(),
      rateEffectiveAt: json['rateEffectiveAt'] != null
          ? DateTime.parse(json['rateEffectiveAt'] as String)
          : null,
      recipientUpiId: json['recipientUpiId'] as String?,
    );
  }
}

/// Ephemeral settlement suggestion computed from net balances (SRS §7.4).
/// Stored separately from actual settlement records.
class SuggestedTransfer {
  const SuggestedTransfer({
    required this.fromUserId,
    required this.toUserId,
    required this.amountMinor,
    required this.currencyCode,
  });

  final String fromUserId;
  final String toUserId;
  final int amountMinor;
  final String currencyCode;
}
