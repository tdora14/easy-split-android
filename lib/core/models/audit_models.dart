// SRS §6 auditLogs, notifications, and receiptOcrJobs collections.

class AuditLogEntry {
  const AuditLogEntry({
    required this.auditId,
    required this.groupId,
    required this.actorUserId,
    required this.entityType,
    required this.entityId,
    required this.action,
    this.beforeSnapshot,
    this.afterSnapshot,
    required this.createdAt,
  });

  final String auditId;
  final String groupId;
  final String actorUserId;
  final String entityType;
  final String entityId;
  final String action;
  final Map<String, dynamic>? beforeSnapshot;
  final Map<String, dynamic>? afterSnapshot;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'auditId': auditId,
    'groupId': groupId,
    'actorUserId': actorUserId,
    'entityType': entityType,
    'entityId': entityId,
    'action': action,
    'beforeSnapshot': beforeSnapshot,
    'afterSnapshot': afterSnapshot,
    'createdAt': createdAt.toIso8601String(),
  };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) {
    return AuditLogEntry(
      auditId: json['auditId'] as String,
      groupId: json['groupId'] as String,
      actorUserId: json['actorUserId'] as String,
      entityType: json['entityType'] as String,
      entityId: json['entityId'] as String,
      action: json['action'] as String,
      beforeSnapshot: json['beforeSnapshot'] as Map<String, dynamic>?,
      afterSnapshot: json['afterSnapshot'] as Map<String, dynamic>?,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}

class AppNotification {
  const AppNotification({
    required this.notificationId,
    required this.userId,
    required this.title,
    required this.message,
    required this.type,
    this.groupId,
    this.senderUserId,
    this.isRead = false,
    required this.createdAt,
  });

  final String notificationId;
  final String userId;
  final String title;
  final String message;
  /// e.g., 'invitation', 'expense', 'settlement', 'reminder'
  final String type;
  final String? groupId;
  final String? senderUserId;
  final bool isRead;
  final DateTime createdAt;

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      notificationId: notificationId,
      userId: userId,
      title: title,
      message: message,
      type: type,
      groupId: groupId,
      senderUserId: senderUserId,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'notificationId': notificationId,
    'userId': userId,
    'title': title,
    'message': message,
    'type': type,
    'groupId': groupId,
    'senderUserId': senderUserId,
    'isRead': isRead,
    'createdAt': createdAt.toIso8601String(),
  };

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      notificationId: json['notificationId'] as String,
      userId: json['userId'] as String,
      title: json['title'] as String,
      message: json['message'] as String,
      type: json['type'] as String,
      groupId: json['groupId'] as String?,
      senderUserId: json['senderUserId'] as String?,
      isRead: json['isRead'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}

enum OcrJobStatus { queued, processing, completed, failed }

class ReceiptLineItem {
  const ReceiptLineItem({
    required this.name,
    required this.amountMinor,
  });

  final String name;
  final int amountMinor;

  Map<String, dynamic> toJson() => {
    'name': name,
    'amountMinor': amountMinor,
  };

  factory ReceiptLineItem.fromJson(Map<String, dynamic> json) {
    return ReceiptLineItem(
      name: json['name'] as String,
      amountMinor: (json['amountMinor'] as num).toInt(),
    );
  }
}

class OcrExtractedData {
  const OcrExtractedData({
    this.merchant,
    this.date,
    this.totalMinor,
    this.taxMinor,
    this.currencyCode = 'INR',
    this.lineItems = const [],
    this.rawText = '',
    this.userConfirmed = false,
  });

  final String? merchant;
  final DateTime? date;
  final int? totalMinor;
  final int? taxMinor;
  final String currencyCode;
  final List<ReceiptLineItem> lineItems;
  final String rawText;
  /// SRS FR-10 & TC-10: OCR values require explicit user confirmation before creating an expense.
  final bool userConfirmed;

  OcrExtractedData copyWith({
    String? merchant,
    DateTime? date,
    int? totalMinor,
    int? taxMinor,
    String? currencyCode,
    List<ReceiptLineItem>? lineItems,
    String? rawText,
    bool? userConfirmed,
  }) {
    return OcrExtractedData(
      merchant: merchant ?? this.merchant,
      date: date ?? this.date,
      totalMinor: totalMinor ?? this.totalMinor,
      taxMinor: taxMinor ?? this.taxMinor,
      currencyCode: currencyCode ?? this.currencyCode,
      lineItems: lineItems ?? this.lineItems,
      rawText: rawText ?? this.rawText,
      userConfirmed: userConfirmed ?? this.userConfirmed,
    );
  }

  Map<String, dynamic> toJson() => {
    'merchant': merchant,
    'date': date?.toIso8601String(),
    'totalMinor': totalMinor,
    'taxMinor': taxMinor,
    'currencyCode': currencyCode,
    'lineItems': lineItems.map((e) => e.toJson()).toList(),
    'rawText': rawText,
    'userConfirmed': userConfirmed,
  };

  factory OcrExtractedData.fromJson(Map<String, dynamic> json) {
    return OcrExtractedData(
      merchant: json['merchant'] as String?,
      date: json['date'] != null ? DateTime.parse(json['date'] as String) : null,
      totalMinor: (json['totalMinor'] as num?)?.toInt(),
      taxMinor: (json['taxMinor'] as num?)?.toInt(),
      currencyCode: json['currencyCode'] as String? ?? 'INR',
      lineItems: (json['lineItems'] as List<dynamic>? ?? const [])
          .map((e) => ReceiptLineItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      rawText: json['rawText'] as String? ?? '',
      userConfirmed: json['userConfirmed'] as bool? ?? false,
    );
  }
}

class ReceiptOcrJob {
  const ReceiptOcrJob({
    required this.jobId,
    required this.userId,
    this.groupId,
    required this.imagePath,
    this.status = OcrJobStatus.queued,
    this.extractedData,
    required this.createdAt,
  });

  final String jobId;
  final String userId;
  final String? groupId;
  final String imagePath;
  final OcrJobStatus status;
  final OcrExtractedData? extractedData;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'jobId': jobId,
    'userId': userId,
    'groupId': groupId,
    'imagePath': imagePath,
    'status': status.name,
    'extractedData': extractedData?.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory ReceiptOcrJob.fromJson(Map<String, dynamic> json) {
    return ReceiptOcrJob(
      jobId: json['jobId'] as String,
      userId: json['userId'] as String,
      groupId: json['groupId'] as String?,
      imagePath: json['imagePath'] as String,
      status: OcrJobStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => OcrJobStatus.completed,
      ),
      extractedData: json['extractedData'] is Map<String, dynamic>
          ? OcrExtractedData.fromJson(
              json['extractedData'] as Map<String, dynamic>,
            )
          : null,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}
