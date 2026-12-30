import '../models/models.dart';

class ReminderValidationResult {
  const ReminderValidationResult({
    required this.allowed,
    this.reason,
  });

  final bool allowed;
  final String? reason;
}

/// Payment reminder rate-limiting, deduplication, quiet-hours and privacy helper
/// (SRS FR-09, §10, TC-12).
class ReminderService {
  static const int maxRemindersPerSenderPerDay = 5;

  static bool isWithinQuietHours(DateTime time, UserPreferences prefs) {
    if (!prefs.quietHoursEnabled) return false;
    final hour = time.hour;
    final start = prefs.quietHoursStartHour;
    final end = prefs.quietHoursEndHour;
    if (start == end) return false;
    if (start > end) {
      // Spans midnight (e.g., 22:00 to 08:00).
      return hour >= start || hour < end;
    }
    return hour >= start && hour < end;
  }

  static ReminderValidationResult validateReminder({
    required String senderUserId,
    required UserProfile recipient,
    required String groupId,
    required int owedAmountMinor,
    required List<AppNotification> existingNotifications,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();

    if (senderUserId == recipient.userId) {
      return const ReminderValidationResult(
        allowed: false,
        reason: 'You cannot send a payment reminder to yourself.',
      );
    }

    if (owedAmountMinor <= 0) {
      return const ReminderValidationResult(
        allowed: false,
        reason: 'This member has no outstanding balance to remind.',
      );
    }

    if (!recipient.preferences.notificationsEnabled) {
      return ReminderValidationResult(
        allowed: false,
        reason: '${recipient.fullName} has opted out of reminder notifications.',
      );
    }

    if (isWithinQuietHours(current, recipient.preferences)) {
      return ReminderValidationResult(
        allowed: false,
        reason:
            'Reminder paused during ${recipient.fullName}\'s quiet hours (${recipient.preferences.quietHoursStartHour}:00–${recipient.preferences.quietHoursEndHour}:00).',
      );
    }

    final cooldown = Duration(hours: recipient.preferences.reminderCooldownHours);
    final recentForPair = existingNotifications.where(
      (n) =>
          n.type == 'reminder' &&
          n.userId == recipient.userId &&
          n.groupId == groupId &&
          current.difference(n.createdAt) < cooldown,
    );
    if (recentForPair.isNotEmpty) {
      return ReminderValidationResult(
        allowed: false,
        reason:
            'Rate limit reached: a reminder was already sent within the last ${recipient.preferences.reminderCooldownHours} hours.',
      );
    }

    final dayAgo = current.subtract(const Duration(hours: 24));
    final senderDailyCount = existingNotifications
        .where(
          (n) =>
              n.type == 'reminder' &&
              n.senderUserId == senderUserId &&
              n.createdAt.isAfter(dayAgo),
        )
        .length;
    if (senderDailyCount >= maxRemindersPerSenderPerDay) {
      return const ReminderValidationResult(
        allowed: false,
        reason: 'Daily reminder limit reached ($maxRemindersPerSenderPerDay/day).',
      );
    }

    return const ReminderValidationResult(allowed: true);
  }

  /// SRS §10: Do not include personal/financial details in push text unless opted in.
  static String buildNotificationBody({
    required UserProfile recipient,
    required String senderName,
    required String groupName,
    required int amountMinor,
    required String currencyCode,
  }) {
    if (!recipient.preferences.includeFinancialDetailsInPush) {
      return 'You have a pending balance reminder in "$groupName". Open Easy Split to view details.';
    }
    final formatted = SupportedCurrencies.formatMinor(
      amountMinor,
      currencyCode,
      includeCode: true,
    );
    return '$senderName sent a reminder for your pending balance of $formatted in "$groupName".';
  }
}
