/// SRS §6 users collection + SRS FR-01 / FR-09 / FR-13 preferences & consents.
enum AccountStatus { active, deactivated, deletionRequested }

class UserPreferences {
  const UserPreferences({
    this.notificationsEnabled = true,
    this.includeFinancialDetailsInPush = false,
    this.quietHoursEnabled = true,
    this.quietHoursStartHour = 22,
    this.quietHoursEndHour = 8,
    this.reminderCooldownHours = 24,
    this.analyticsConsent = false,
    this.ocrConsent = true,
    this.personalizedAdsConsent = false,
  });

  final bool notificationsEnabled;
  /// SRS §10: Do not include personal/financial details in push text unless opted in.
  final bool includeFinancialDetailsInPush;
  final bool quietHoursEnabled;
  final int quietHoursStartHour;
  final int quietHoursEndHour;
  final int reminderCooldownHours;
  final bool analyticsConsent;
  final bool ocrConsent;
  final bool personalizedAdsConsent;

  UserPreferences copyWith({
    bool? notificationsEnabled,
    bool? includeFinancialDetailsInPush,
    bool? quietHoursEnabled,
    int? quietHoursStartHour,
    int? quietHoursEndHour,
    int? reminderCooldownHours,
    bool? analyticsConsent,
    bool? ocrConsent,
    bool? personalizedAdsConsent,
  }) {
    return UserPreferences(
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      includeFinancialDetailsInPush:
          includeFinancialDetailsInPush ?? this.includeFinancialDetailsInPush,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietHoursStartHour: quietHoursStartHour ?? this.quietHoursStartHour,
      quietHoursEndHour: quietHoursEndHour ?? this.quietHoursEndHour,
      reminderCooldownHours:
          reminderCooldownHours ?? this.reminderCooldownHours,
      analyticsConsent: analyticsConsent ?? this.analyticsConsent,
      ocrConsent: ocrConsent ?? this.ocrConsent,
      personalizedAdsConsent:
          personalizedAdsConsent ?? this.personalizedAdsConsent,
    );
  }

  Map<String, dynamic> toJson() => {
    'notificationsEnabled': notificationsEnabled,
    'includeFinancialDetailsInPush': includeFinancialDetailsInPush,
    'quietHoursEnabled': quietHoursEnabled,
    'quietHoursStartHour': quietHoursStartHour,
    'quietHoursEndHour': quietHoursEndHour,
    'reminderCooldownHours': reminderCooldownHours,
    'analyticsConsent': analyticsConsent,
    'ocrConsent': ocrConsent,
    'personalizedAdsConsent': personalizedAdsConsent,
  };

  factory UserPreferences.fromJson(Map<String, dynamic> json) {
    return UserPreferences(
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      includeFinancialDetailsInPush:
          json['includeFinancialDetailsInPush'] as bool? ?? false,
      quietHoursEnabled: json['quietHoursEnabled'] as bool? ?? true,
      quietHoursStartHour: json['quietHoursStartHour'] as int? ?? 22,
      quietHoursEndHour: json['quietHoursEndHour'] as int? ?? 8,
      reminderCooldownHours: json['reminderCooldownHours'] as int? ?? 24,
      analyticsConsent: json['analyticsConsent'] as bool? ?? false,
      ocrConsent: json['ocrConsent'] as bool? ?? true,
      personalizedAdsConsent: json['personalizedAdsConsent'] as bool? ?? false,
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.userId,
    required this.fullName,
    this.email,
    this.mobileNumber,
    this.profileImageUrl,
    this.upiId,
    this.defaultCurrency = 'INR',
    required this.createdAt,
    this.accountStatus = AccountStatus.active,
    this.preferences = const UserPreferences(),
  });

  final String userId;
  final String fullName;
  final String? email;
  final String? mobileNumber;
  final String? profileImageUrl;
  final String? upiId;
  final String defaultCurrency;
  final DateTime createdAt;
  final AccountStatus accountStatus;
  final UserPreferences preferences;

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? fullName,
    String? email,
    String? mobileNumber,
    String? profileImageUrl,
    String? upiId,
    bool clearUpiId = false,
    String? defaultCurrency,
    AccountStatus? accountStatus,
    UserPreferences? preferences,
  }) {
    return UserProfile(
      userId: userId,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      mobileNumber: mobileNumber ?? this.mobileNumber,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      upiId: clearUpiId ? null : (upiId ?? this.upiId),
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      createdAt: createdAt,
      accountStatus: accountStatus ?? this.accountStatus,
      preferences: preferences ?? this.preferences,
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'fullName': fullName,
    'email': email,
    'mobileNumber': mobileNumber,
    'profileImageUrl': profileImageUrl,
    'upiId': upiId,
    'defaultCurrency': defaultCurrency,
    'createdAt': createdAt.toIso8601String(),
    'accountStatus': accountStatus.name,
    'preferences': preferences.toJson(),
  };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      userId: json['userId'] as String,
      fullName: json['fullName'] as String,
      email: json['email'] as String?,
      mobileNumber: json['mobileNumber'] as String?,
      profileImageUrl: json['profileImageUrl'] as String?,
      upiId: json['upiId'] as String?,
      defaultCurrency: json['defaultCurrency'] as String? ?? 'INR',
      createdAt: DateTime.parse(json['createdAt'] as String),
      accountStatus: AccountStatus.values.firstWhere(
        (e) => e.name == json['accountStatus'],
        orElse: () => AccountStatus.active,
      ),
      preferences: json['preferences'] is Map<String, dynamic>
          ? UserPreferences.fromJson(json['preferences'] as Map<String, dynamic>)
          : const UserPreferences(),
    );
  }
}
