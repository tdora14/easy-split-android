// SRS §6 expenses and expenseSplits collections, plus FR-11 fixed conversion metadata.

enum SplitType { equal, exact, percentage, shares }

enum ExpenseStatus { active, voided }

class ExpenseCategory {
  static const List<String> defaults = [
    'Food & Dining',
    'Groceries',
    'Transport & Fuel',
    'Stay & Rent',
    'Utilities',
    'Entertainment',
    'Shopping',
    'Medical',
    'Office Supplies',
    'Other',
  ];
}

class ExpenseSplit {
  const ExpenseSplit({
    required this.splitId,
    required this.expenseId,
    required this.userId,
    required this.shareAmountMinor,
    this.percentage,
    this.shares,
  });

  final String splitId;
  final String expenseId;
  final String userId;
  /// Stored in integer minor units of the expense's original currency (SRS §6).
  final int shareAmountMinor;
  final double? percentage;
  final double? shares;

  ExpenseSplit copyWith({
    String? splitId,
    String? expenseId,
    String? userId,
    int? shareAmountMinor,
    double? percentage,
    double? shares,
  }) {
    return ExpenseSplit(
      splitId: splitId ?? this.splitId,
      expenseId: expenseId ?? this.expenseId,
      userId: userId ?? this.userId,
      shareAmountMinor: shareAmountMinor ?? this.shareAmountMinor,
      percentage: percentage ?? this.percentage,
      shares: shares ?? this.shares,
    );
  }

  Map<String, dynamic> toJson() => {
    'splitId': splitId,
    'expenseId': expenseId,
    'userId': userId,
    'shareAmountMinor': shareAmountMinor,
    'percentage': percentage,
    'shares': shares,
  };

  factory ExpenseSplit.fromJson(Map<String, dynamic> json) {
    return ExpenseSplit(
      splitId: json['splitId'] as String,
      expenseId: json['expenseId'] as String,
      userId: json['userId'] as String,
      shareAmountMinor: (json['shareAmountMinor'] as num).toInt(),
      percentage: (json['percentage'] as num?)?.toDouble(),
      shares: (json['shares'] as num?)?.toDouble(),
    );
  }
}

/// Multi-currency snapshot captured at expense creation (SRS FR-11 & §7.6).
/// Historical expenses are never silently revalued when rates change.
class CurrencyConversionSnapshot {
  const CurrencyConversionSnapshot({
    required this.baseCurrency,
    required this.conversionRate,
    required this.convertedTotalMinor,
    required this.rateEffectiveAt,
    required this.rateSource,
  });

  final String baseCurrency;
  final double conversionRate;
  final int convertedTotalMinor;
  final DateTime rateEffectiveAt;
  final String rateSource;

  Map<String, dynamic> toJson() => {
    'baseCurrency': baseCurrency,
    'conversionRate': conversionRate,
    'convertedTotalMinor': convertedTotalMinor,
    'rateEffectiveAt': rateEffectiveAt.toIso8601String(),
    'rateSource': rateSource,
  };

  factory CurrencyConversionSnapshot.fromJson(Map<String, dynamic> json) {
    return CurrencyConversionSnapshot(
      baseCurrency: json['baseCurrency'] as String,
      conversionRate: (json['conversionRate'] as num).toDouble(),
      convertedTotalMinor: (json['convertedTotalMinor'] as num).toInt(),
      rateEffectiveAt: DateTime.parse(json['rateEffectiveAt'] as String),
      rateSource: json['rateSource'] as String,
    );
  }
}

class ExpenseRecord {
  const ExpenseRecord({
    required this.expenseId,
    required this.groupId,
    required this.description,
    required this.totalAmountMinor,
    required this.currencyCode,
    required this.paidBy,
    required this.category,
    required this.splitType,
    required this.expenseDate,
    this.receiptUrl,
    this.notes,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.updatedBy,
    this.status = ExpenseStatus.active,
    required this.splits,
    this.conversionSnapshot,
  });

  final String expenseId;
  final String groupId;
  final String description;
  final int totalAmountMinor;
  final String currencyCode;
  final String paidBy;
  final String category;
  final SplitType splitType;
  final DateTime expenseDate;
  final String? receiptUrl;
  final String? notes;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? updatedBy;
  final ExpenseStatus status;
  final List<ExpenseSplit> splits;
  final CurrencyConversionSnapshot? conversionSnapshot;

  bool get isVoided => status == ExpenseStatus.voided;

  ExpenseRecord copyWith({
    String? description,
    int? totalAmountMinor,
    String? currencyCode,
    String? paidBy,
    String? category,
    SplitType? splitType,
    DateTime? expenseDate,
    String? receiptUrl,
    String? notes,
    DateTime? updatedAt,
    String? updatedBy,
    ExpenseStatus? status,
    List<ExpenseSplit>? splits,
    CurrencyConversionSnapshot? conversionSnapshot,
  }) {
    return ExpenseRecord(
      expenseId: expenseId,
      groupId: groupId,
      description: description ?? this.description,
      totalAmountMinor: totalAmountMinor ?? this.totalAmountMinor,
      currencyCode: currencyCode ?? this.currencyCode,
      paidBy: paidBy ?? this.paidBy,
      category: category ?? this.category,
      splitType: splitType ?? this.splitType,
      expenseDate: expenseDate ?? this.expenseDate,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      notes: notes ?? this.notes,
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
      status: status ?? this.status,
      splits: splits ?? this.splits,
      conversionSnapshot: conversionSnapshot ?? this.conversionSnapshot,
    );
  }

  Map<String, dynamic> toJson() => {
    'expenseId': expenseId,
    'groupId': groupId,
    'description': description,
    'totalAmountMinor': totalAmountMinor,
    'currencyCode': currencyCode,
    'paidBy': paidBy,
    'category': category,
    'splitType': splitType.name,
    'expenseDate': expenseDate.toIso8601String(),
    'receiptUrl': receiptUrl,
    'notes': notes,
    'createdBy': createdBy,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'updatedBy': updatedBy,
    'status': status.name,
    'splits': splits.map((s) => s.toJson()).toList(),
    'conversionSnapshot': conversionSnapshot?.toJson(),
  };

  factory ExpenseRecord.fromJson(Map<String, dynamic> json) {
    return ExpenseRecord(
      expenseId: json['expenseId'] as String,
      groupId: json['groupId'] as String,
      description: json['description'] as String,
      totalAmountMinor: (json['totalAmountMinor'] as num).toInt(),
      currencyCode: json['currencyCode'] as String,
      paidBy: json['paidBy'] as String,
      category: json['category'] as String? ?? 'Other',
      splitType: SplitType.values.firstWhere(
        (e) => e.name == json['splitType'],
        orElse: () => SplitType.equal,
      ),
      expenseDate: DateTime.parse(json['expenseDate'] as String),
      receiptUrl: json['receiptUrl'] as String?,
      notes: json['notes'] as String?,
      createdBy: json['createdBy'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      updatedBy: json['updatedBy'] as String?,
      status: ExpenseStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => ExpenseStatus.active,
      ),
      splits: (json['splits'] as List<dynamic>? ?? const [])
          .map((e) => ExpenseSplit.fromJson(e as Map<String, dynamic>))
          .toList(),
      conversionSnapshot: json['conversionSnapshot'] is Map<String, dynamic>
          ? CurrencyConversionSnapshot.fromJson(
              json['conversionSnapshot'] as Map<String, dynamic>,
            )
          : null,
    );
  }
}
