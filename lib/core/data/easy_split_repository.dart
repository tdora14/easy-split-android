import '../models/models.dart';

class AuthorizationException implements Exception {
  const AuthorizationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class RepositoryException implements Exception {
  const RepositoryException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Snapshot of everything the currently authenticated user is authorized to view.
class AppDataSnapshot {
  const AppDataSnapshot({
    required this.currentUser,
    required this.usersById,
    required this.groups,
    required this.membersByGroup,
    required this.invitations,
    required this.expensesByGroup,
    required this.settlementsByGroup,
    required this.auditLogsByGroup,
    required this.notifications,
    required this.exchangeRates,
    required this.ocrJobs,
  });

  final UserProfile? currentUser;
  final Map<String, UserProfile> usersById;
  final List<ExpenseGroup> groups;
  final Map<String, List<GroupMember>> membersByGroup;
  final List<GroupInvitation> invitations;
  final Map<String, List<ExpenseRecord>> expensesByGroup;
  final Map<String, List<SettlementRecord>> settlementsByGroup;
  final Map<String, List<AuditLogEntry>> auditLogsByGroup;
  final List<AppNotification> notifications;
  final List<ExchangeRateRecord> exchangeRates;
  final List<ReceiptOcrJob> ocrJobs;
}

/// Repository contract shared by the offline-first local repository and the
/// Cloud Firestore / Firebase repository (SRS §5.2 & Appendix A).
abstract class EasySplitRepository {
  String get backendLabel;

  Future<void> initialize();

  Future<AppDataSnapshot> loadSnapshot();

  // --- FR-01: Auth & Profile ---
  Future<UserProfile> register({
    required String fullName,
    String? email,
    String? mobileNumber,
    required String passwordOrOtp,
    String defaultCurrency = 'INR',
    String? upiId,
  });

  Future<UserProfile> login({
    required String identifier,
    required String passwordOrOtp,
  });

  Future<void> logout();

  Future<String> requestAccountRecovery(String identifier);

  Future<UserProfile> updateProfile(UserProfile updated);

  /// SRS FR-01, §10, TC-15: Deactivate/anonymize user profile while retaining
  /// legally required financial audit trails with anonymized references.
  Future<void> deleteAccount({required String userId, required String reason});

  // --- FR-02: Groups & Membership ---
  Future<ExpenseGroup> getAuthorizedGroup({
    required String groupId,
    required String actorUserId,
  });

  Future<ExpenseGroup> createGroup({
    required String actorUserId,
    required String groupName,
    String? description,
    required String category,
    required String baseCurrency,
    List<String> inviteeIdentifiers = const [],
  });

  Future<ExpenseGroup> updateGroup({
    required String actorUserId,
    required ExpenseGroup updatedGroup,
  });

  Future<ExpenseGroup> archiveGroup({
    required String actorUserId,
    required String groupId,
  });

  Future<GroupInvitation> inviteMember({
    required String actorUserId,
    required String groupId,
    required String inviteeIdentifier,
    String? inviteeName,
  });

  Future<void> respondToInvitation({
    required String actorUserId,
    required String invitationId,
    required bool accept,
  });

  Future<void> updateMemberRole({
    required String actorUserId,
    required String groupId,
    required String targetUserId,
    required GroupRole newRole,
  });

  Future<void> removeMember({
    required String actorUserId,
    required String groupId,
    required String targetUserId,
  });

  // --- FR-03 & FR-04: Expenses & Splits ---
  Future<ExpenseRecord> createExpense({
    required String actorUserId,
    required String groupId,
    required String description,
    required int totalAmountMinor,
    required String currencyCode,
    required String paidBy,
    required String category,
    required SplitType splitType,
    required DateTime expenseDate,
    required List<String> participantIds,
    Map<String, int>? exactMinorByUser,
    Map<String, double>? percentageByUser,
    Map<String, double>? sharesByUser,
    String? receiptUrl,
    String? notes,
    ExchangeRateRecord? explicitRate,
  });

  Future<ExpenseRecord> updateExpense({
    required String actorUserId,
    required String expenseId,
    required String groupId,
    required String description,
    required int totalAmountMinor,
    required String currencyCode,
    required String paidBy,
    required String category,
    required SplitType splitType,
    required DateTime expenseDate,
    required List<String> participantIds,
    Map<String, int>? exactMinorByUser,
    Map<String, double>? percentageByUser,
    Map<String, double>? sharesByUser,
    String? receiptUrl,
    String? notes,
  });

  Future<ExpenseRecord> voidExpense({
    required String actorUserId,
    required String groupId,
    required String expenseId,
    String? reason,
  });

  // --- FR-06, FR-07, FR-08: Settlements ---
  Future<SettlementRecord> recordSettlement({
    required String actorUserId,
    required String groupId,
    required String paidBy,
    required String paidTo,
    required int amountMinor,
    required String currencyCode,
    required PaymentMode paymentMode,
    required String idempotencyKey,
    String? transactionReference,
    String? note,
    String? recipientUpiId,
    bool confirmImmediately = false,
  });

  Future<SettlementRecord> updateSettlementStatus({
    required String actorUserId,
    required String groupId,
    required String settlementId,
    required PaymentStatus newStatus,
    String? transactionReference,
    String? note,
  });

  // --- FR-09: Notifications & Reminders ---
  Future<AppNotification> sendPaymentReminder({
    required String actorUserId,
    required String groupId,
    required String recipientUserId,
    required int owedAmountMinor,
    required String currencyCode,
    DateTime? now,
  });

  Future<void> markNotificationRead(String notificationId);
  Future<void> markAllNotificationsRead(String userId);

  // --- FR-10: OCR Jobs ---
  Future<ReceiptOcrJob> saveOcrJob(ReceiptOcrJob job);

  // --- Demo / Reset helper ---
  Future<void> resetDemoData();
}
