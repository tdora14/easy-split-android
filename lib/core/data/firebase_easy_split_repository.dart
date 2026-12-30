import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:uuid/uuid.dart';
import '../ledger/currency_converter.dart';
import '../ledger/split_calculator.dart';
import '../models/models.dart';
import '../services/reminder_service.dart';
import 'easy_split_repository.dart';

/// Production Cloud Firestore + Firebase Auth repository matching SRS §5.1 & §6.
/// Automatically used when Firebase is initialized (e.g., after adding
/// `android/app/google-services.json` and running `flutterfire configure`).
class FirebaseEasySplitRepository implements EasySplitRepository {
  FirebaseEasySplitRepository([this._auth, this._firestore]);

  static const _uuid = Uuid();

  FirebaseAuth? _auth;
  FirebaseFirestore? _firestore;

  FirebaseAuth get auth => _auth ??= FirebaseAuth.instance;
  FirebaseFirestore get db => _firestore ??= FirebaseFirestore.instance;

  static bool get isFirebaseAvailable {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  String get backendLabel => 'Firebase Cloud Firestore';

  @override
  Future<void> initialize() async {
    if (!isFirebaseAvailable) {
      throw const RepositoryException(
        'Firebase is not configured. Add google-services.json or use Local Offline Mode.',
      );
    }
    db.settings = const Settings(persistenceEnabled: true);
  }

  CollectionReference<Map<String, dynamic>> get _usersCol =>
      db.collection('users');
  CollectionReference<Map<String, dynamic>> get _groupsCol =>
      db.collection('groups');
  CollectionReference<Map<String, dynamic>> get _membersCol =>
      db.collection('groupMembers');
  CollectionReference<Map<String, dynamic>> get _invitationsCol =>
      db.collection('invitations');
  CollectionReference<Map<String, dynamic>> get _expensesCol =>
      db.collection('expenses');
  CollectionReference<Map<String, dynamic>> get _settlementsCol =>
      db.collection('settlements');
  CollectionReference<Map<String, dynamic>> get _auditCol =>
      db.collection('auditLogs');
  CollectionReference<Map<String, dynamic>> get _notificationsCol =>
      db.collection('notifications');
  CollectionReference<Map<String, dynamic>> get _ratesCol =>
      db.collection('exchangeRates');
  CollectionReference<Map<String, dynamic>> get _ocrCol =>
      db.collection('receiptOcrJobs');

  @override
  Future<AppDataSnapshot> loadSnapshot() async {
    final fbUser = auth.currentUser;
    if (fbUser == null) {
      return const AppDataSnapshot(
        currentUser: null,
        usersById: {},
        groups: [],
        membersByGroup: {},
        invitations: [],
        expensesByGroup: {},
        settlementsByGroup: {},
        auditLogsByGroup: {},
        notifications: [],
        exchangeRates: [],
        ocrJobs: [],
      );
    }

    final userDoc = await _usersCol.doc(fbUser.uid).get();
    final currentUser = userDoc.exists
        ? UserProfile.fromJson(userDoc.data()!)
        : UserProfile(
            userId: fbUser.uid,
            fullName: fbUser.displayName ?? 'Easy Split User',
            email: fbUser.email,
            mobileNumber: fbUser.phoneNumber,
            createdAt: DateTime.now(),
          );

    final membershipSnap = await _membersCol
        .where('userId', isEqualTo: fbUser.uid)
        .where('status', isEqualTo: MembershipStatus.active.name)
        .get();
    final groupIds = membershipSnap.docs
        .map((d) => d.data()['groupId'] as String)
        .toSet()
        .toList();

    final groups = <ExpenseGroup>[];
    final membersByGroup = <String, List<GroupMember>>{};
    final expensesByGroup = <String, List<ExpenseRecord>>{};
    final settlementsByGroup = <String, List<SettlementRecord>>{};
    final auditLogsByGroup = <String, List<AuditLogEntry>>{};
    final userIdsToLoad = <String>{currentUser.userId};

    for (final gid in groupIds) {
      final gDoc = await _groupsCol.doc(gid).get();
      if (!gDoc.exists) continue;
      groups.add(ExpenseGroup.fromJson(gDoc.data()!));

      final mSnap = await _membersCol.where('groupId', isEqualTo: gid).get();
      final members = mSnap.docs
          .map((d) => GroupMember.fromJson(d.data()))
          .toList();
      membersByGroup[gid] = members;
      for (final m in members) {
        userIdsToLoad.add(m.userId);
      }

      final eSnap = await _expensesCol
          .where('groupId', isEqualTo: gid)
          .orderBy('expenseDate', descending: true)
          .get();
      expensesByGroup[gid] = eSnap.docs
          .map((d) => ExpenseRecord.fromJson(d.data()))
          .toList();

      final sSnap = await _settlementsCol
          .where('groupId', isEqualTo: gid)
          .orderBy('createdAt', descending: true)
          .get();
      settlementsByGroup[gid] = sSnap.docs
          .map((d) => SettlementRecord.fromJson(d.data()))
          .toList();

      final aSnap = await _auditCol
          .where('groupId', isEqualTo: gid)
          .orderBy('createdAt', descending: true)
          .limit(50)
          .get();
      auditLogsByGroup[gid] = aSnap.docs
          .map((d) => AuditLogEntry.fromJson(d.data()))
          .toList();
    }

    final usersById = <String, UserProfile>{currentUser.userId: currentUser};
    for (final uid in userIdsToLoad) {
      if (usersById.containsKey(uid)) continue;
      final doc = await _usersCol.doc(uid).get();
      if (doc.exists) {
        usersById[uid] = UserProfile.fromJson(doc.data()!);
      }
    }

    final notifSnap = await _notificationsCol
        .where('userId', isEqualTo: currentUser.userId)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .get();
    final notifications = notifSnap.docs
        .map((d) => AppNotification.fromJson(d.data()))
        .toList();

    final invSnap = currentUser.email != null
        ? await _invitationsCol
              .where('inviteeIdentifier', isEqualTo: currentUser.email)
              .get()
        : null;
    final invitations = invSnap?.docs
            .map((d) => GroupInvitation.fromJson(d.data()))
            .toList() ??
        const <GroupInvitation>[];

    final rateSnap = await _ratesCol.limit(25).get();
    final rates = rateSnap.docs
        .map((d) => ExchangeRateRecord.fromJson(d.data()))
        .toList();

    final ocrSnap = await _ocrCol
        .where('userId', isEqualTo: currentUser.userId)
        .orderBy('createdAt', descending: true)
        .limit(20)
        .get();
    final ocrJobs = ocrSnap.docs
        .map((d) => ReceiptOcrJob.fromJson(d.data()))
        .toList();

    return AppDataSnapshot(
      currentUser: currentUser,
      usersById: usersById,
      groups: groups,
      membersByGroup: membersByGroup,
      invitations: invitations,
      expensesByGroup: expensesByGroup,
      settlementsByGroup: settlementsByGroup,
      auditLogsByGroup: auditLogsByGroup,
      notifications: notifications,
      exchangeRates: rates,
      ocrJobs: ocrJobs,
    );
  }

  @override
  Future<UserProfile> register({
    required String fullName,
    String? email,
    String? mobileNumber,
    required String passwordOrOtp,
    String defaultCurrency = 'INR',
    String? upiId,
  }) async {
    if (email == null || email.trim().isEmpty) {
      throw const RepositoryException(
        'Email is required for Firebase email/password registration.',
      );
    }
    final cred = await auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: passwordOrOtp,
    );
    final profile = UserProfile(
      userId: cred.user!.uid,
      fullName: fullName.trim(),
      email: email.trim().toLowerCase(),
      mobileNumber: mobileNumber?.trim(),
      upiId: upiId?.trim(),
      defaultCurrency: defaultCurrency.toUpperCase(),
      createdAt: DateTime.now(),
    );
    await _usersCol.doc(profile.userId).set(profile.toJson());
    return profile;
  }

  @override
  Future<UserProfile> login({
    required String identifier,
    required String passwordOrOtp,
  }) async {
    final cred = await auth.signInWithEmailAndPassword(
      email: identifier.trim(),
      password: passwordOrOtp,
    );
    final doc = await _usersCol.doc(cred.user!.uid).get();
    if (doc.exists) return UserProfile.fromJson(doc.data()!);
    return UserProfile(
      userId: cred.user!.uid,
      fullName: cred.user!.displayName ?? 'Easy Split User',
      email: cred.user!.email,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> logout() => auth.signOut();

  @override
  Future<String> requestAccountRecovery(String identifier) async {
    await auth.sendPasswordResetEmail(email: identifier.trim());
    return 'Password reset instructions sent to $identifier.';
  }

  @override
  Future<UserProfile> updateProfile(UserProfile updated) async {
    await _usersCol.doc(updated.userId).set(updated.toJson(), SetOptions(merge: true));
    return updated;
  }

  @override
  Future<void> deleteAccount({
    required String userId,
    required String reason,
  }) async {
    await _usersCol.doc(userId).update({
      'fullName': 'Deleted User',
      'email': null,
      'mobileNumber': null,
      'upiId': null,
      'accountStatus': AccountStatus.deletionRequested.name,
    });
    await auth.signOut();
  }

  @override
  Future<ExpenseGroup> getAuthorizedGroup({
    required String groupId,
    required String actorUserId,
  }) async {
    final mSnap = await _membersCol
        .where('groupId', isEqualTo: groupId)
        .where('userId', isEqualTo: actorUserId)
        .where('status', isEqualTo: MembershipStatus.active.name)
        .limit(1)
        .get();
    if (mSnap.docs.isEmpty) {
      throw const AuthorizationException(
        'Access denied: not an active member of this group.',
      );
    }
    final gDoc = await _groupsCol.doc(groupId).get();
    if (!gDoc.exists) throw const RepositoryException('Group not found.');
    return ExpenseGroup.fromJson(gDoc.data()!);
  }

  @override
  Future<ExpenseGroup> createGroup({
    required String actorUserId,
    required String groupName,
    String? description,
    required String category,
    required String baseCurrency,
    List<String> inviteeIdentifiers = const [],
  }) async {
    final now = DateTime.now();
    final group = ExpenseGroup(
      groupId: 'grp_${_uuid.v4().substring(0, 8)}',
      groupName: groupName.trim(),
      description: description?.trim(),
      category: category,
      createdBy: actorUserId,
      baseCurrency: baseCurrency.toUpperCase(),
      createdAt: now,
    );
    final membershipId = '${group.groupId}_$actorUserId';
    final adminMember = GroupMember(
      membershipId: membershipId,
      groupId: group.groupId,
      userId: actorUserId,
      role: GroupRole.admin,
      joinedAt: now,
    );
    final batch = db.batch();
    batch.set(_groupsCol.doc(group.groupId), group.toJson());
    batch.set(_membersCol.doc(membershipId), adminMember.toJson());
    await batch.commit();

    for (final id in inviteeIdentifiers) {
      if (id.trim().isNotEmpty) {
        await inviteMember(
          actorUserId: actorUserId,
          groupId: group.groupId,
          inviteeIdentifier: id.trim(),
        );
      }
    }
    return group;
  }

  @override
  Future<ExpenseGroup> updateGroup({
    required String actorUserId,
    required ExpenseGroup updatedGroup,
  }) async {
    await _groupsCol.doc(updatedGroup.groupId).set(
      updatedGroup.toJson(),
      SetOptions(merge: true),
    );
    return updatedGroup;
  }

  @override
  Future<ExpenseGroup> archiveGroup({
    required String actorUserId,
    required String groupId,
  }) async {
    final group = await getAuthorizedGroup(
      groupId: groupId,
      actorUserId: actorUserId,
    );
    final archived = group.copyWith(status: GroupStatus.archived);
    await _groupsCol.doc(groupId).update({'status': GroupStatus.archived.name});
    return archived;
  }

  @override
  Future<GroupInvitation> inviteMember({
    required String actorUserId,
    required String groupId,
    required String inviteeIdentifier,
    String? inviteeName,
  }) async {
    final token = _uuid.v4();
    final inv = GroupInvitation(
      invitationId: 'inv_${_uuid.v4().substring(0, 8)}',
      groupId: groupId,
      invitedBy: actorUserId,
      inviteeIdentifier: inviteeIdentifier.trim(),
      inviteeName: inviteeName,
      tokenHash: sha256.convert(utf8.encode(token)).toString(),
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );
    await _invitationsCol.doc(inv.invitationId).set(inv.toJson());
    return inv;
  }

  @override
  Future<void> respondToInvitation({
    required String actorUserId,
    required String invitationId,
    required bool accept,
  }) async {
    final doc = await _invitationsCol.doc(invitationId).get();
    if (!doc.exists) throw const RepositoryException('Invitation not found.');
    final inv = GroupInvitation.fromJson(doc.data()!);
    final batch = db.batch();
    batch.update(_invitationsCol.doc(invitationId), {
      'status': accept
          ? InvitationStatus.accepted.name
          : InvitationStatus.revoked.name,
    });
    if (accept) {
      final membershipId = '${inv.groupId}_$actorUserId';
      batch.set(
        _membersCol.doc(membershipId),
        GroupMember(
          membershipId: membershipId,
          groupId: inv.groupId,
          userId: actorUserId,
          role: GroupRole.member,
          joinedAt: DateTime.now(),
        ).toJson(),
      );
    }
    await batch.commit();
  }

  @override
  Future<void> updateMemberRole({
    required String actorUserId,
    required String groupId,
    required String targetUserId,
    required GroupRole newRole,
  }) async {
    await _membersCol.doc('${groupId}_$targetUserId').update({
      'role': newRole.name,
    });
  }

  @override
  Future<void> removeMember({
    required String actorUserId,
    required String groupId,
    required String targetUserId,
  }) async {
    await _membersCol.doc('${groupId}_$targetUserId').update({
      'status': MembershipStatus.removed.name,
    });
  }

  @override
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
  }) async {
    final group = await getAuthorizedGroup(
      groupId: groupId,
      actorUserId: actorUserId,
    );
    final expenseId = 'exp_${_uuid.v4().substring(0, 8)}';
    final splitResult = SplitCalculator.calculate(
      expenseId: expenseId,
      totalAmountMinor: totalAmountMinor,
      splitType: splitType,
      participantIds: participantIds,
      exactMinorByUser: exactMinorByUser,
      percentageByUser: percentageByUser,
      sharesByUser: sharesByUser,
    );

    final snapshot = currencyCode.toUpperCase() != group.baseCurrency.toUpperCase()
        ? CurrencyConverter.buildExpenseSnapshot(
            originalAmountMinor: totalAmountMinor,
            originalCurrency: currencyCode,
            groupBaseCurrency: group.baseCurrency,
            explicitRate: explicitRate,
          )
        : null;

    final now = DateTime.now();
    final record = ExpenseRecord(
      expenseId: expenseId,
      groupId: groupId,
      description: description.trim(),
      totalAmountMinor: totalAmountMinor,
      currencyCode: currencyCode.toUpperCase(),
      paidBy: paidBy,
      category: category,
      splitType: splitType,
      expenseDate: expenseDate,
      receiptUrl: receiptUrl,
      notes: notes,
      createdBy: actorUserId,
      createdAt: now,
      updatedAt: now,
      updatedBy: actorUserId,
      splits: splitResult.splits,
      conversionSnapshot: snapshot,
    );

    await db.runTransaction((tx) async {
      tx.set(_expensesCol.doc(expenseId), record.toJson());
      final auditId = _uuid.v4();
      tx.set(
        _auditCol.doc(auditId),
        AuditLogEntry(
          auditId: auditId,
          groupId: groupId,
          actorUserId: actorUserId,
          entityType: 'expense',
          entityId: expenseId,
          action: 'created',
          afterSnapshot: {'totalAmountMinor': totalAmountMinor},
          createdAt: now,
        ).toJson(),
      );
    });
    return record;
  }

  @override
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
  }) async {
    final doc = await _expensesCol.doc(expenseId).get();
    if (!doc.exists) throw const RepositoryException('Expense not found.');
    final before = ExpenseRecord.fromJson(doc.data()!);
    final splitResult = SplitCalculator.calculate(
      expenseId: expenseId,
      totalAmountMinor: totalAmountMinor,
      splitType: splitType,
      participantIds: participantIds,
      exactMinorByUser: exactMinorByUser,
      percentageByUser: percentageByUser,
      sharesByUser: sharesByUser,
    );
    final updated = before.copyWith(
      description: description.trim(),
      totalAmountMinor: totalAmountMinor,
      currencyCode: currencyCode.toUpperCase(),
      paidBy: paidBy,
      category: category,
      splitType: splitType,
      expenseDate: expenseDate,
      receiptUrl: receiptUrl,
      notes: notes,
      updatedAt: DateTime.now(),
      updatedBy: actorUserId,
      splits: splitResult.splits,
    );
    await _expensesCol.doc(expenseId).set(updated.toJson());
    return updated;
  }

  @override
  Future<ExpenseRecord> voidExpense({
    required String actorUserId,
    required String groupId,
    required String expenseId,
    String? reason,
  }) async {
    final doc = await _expensesCol.doc(expenseId).get();
    if (!doc.exists) throw const RepositoryException('Expense not found.');
    final before = ExpenseRecord.fromJson(doc.data()!);
    final voided = before.copyWith(
      status: ExpenseStatus.voided,
      updatedAt: DateTime.now(),
      updatedBy: actorUserId,
    );
    await _expensesCol.doc(expenseId).update({
      'status': ExpenseStatus.voided.name,
      'updatedAt': voided.updatedAt.toIso8601String(),
      'updatedBy': actorUserId,
    });
    return voided;
  }

  @override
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
  }) async {
    final docRef = _settlementsCol.doc(idempotencyKey);
    return db.runTransaction((tx) async {
      final existing = await tx.get(docRef);
      if (existing.exists) {
        return SettlementRecord.fromJson(existing.data()!);
      }
      final status = paymentMode == PaymentMode.upi
          ? PaymentStatus.pending
          : (confirmImmediately
                ? PaymentStatus.confirmed
                : PaymentStatus.pending);
      final now = DateTime.now();
      final record = SettlementRecord(
        settlementId: idempotencyKey,
        groupId: groupId,
        paidBy: paidBy,
        paidTo: paidTo,
        amountMinor: amountMinor,
        currencyCode: currencyCode.toUpperCase(),
        paymentMode: paymentMode,
        transactionReference: transactionReference,
        note: note,
        paymentStatus: status,
        idempotencyKey: idempotencyKey,
        createdAt: now,
        confirmedAt: status == PaymentStatus.confirmed ? now : null,
        recipientUpiId: recipientUpiId,
      );
      tx.set(docRef, record.toJson());
      return record;
    });
  }

  @override
  Future<SettlementRecord> updateSettlementStatus({
    required String actorUserId,
    required String groupId,
    required String settlementId,
    required PaymentStatus newStatus,
    String? transactionReference,
    String? note,
  }) async {
    final doc = await _settlementsCol.doc(settlementId).get();
    if (!doc.exists) throw const RepositoryException('Settlement not found.');
    final before = SettlementRecord.fromJson(doc.data()!);
    final updated = before.copyWith(
      paymentStatus: newStatus,
      transactionReference: transactionReference ?? before.transactionReference,
      note: note ?? before.note,
      confirmedAt: newStatus == PaymentStatus.confirmed
          ? DateTime.now()
          : before.confirmedAt,
    );
    await _settlementsCol.doc(settlementId).set(updated.toJson());
    return updated;
  }

  @override
  Future<AppNotification> sendPaymentReminder({
    required String actorUserId,
    required String groupId,
    required String recipientUserId,
    required int owedAmountMinor,
    required String currencyCode,
    DateTime? now,
  }) async {
    final recipientDoc = await _usersCol.doc(recipientUserId).get();
    if (!recipientDoc.exists) {
      throw const RepositoryException('Recipient not found.');
    }
    final recipient = UserProfile.fromJson(recipientDoc.data()!);
    final notifSnap = await _notificationsCol
        .where('userId', isEqualTo: recipientUserId)
        .where('type', isEqualTo: 'reminder')
        .get();
    final existing = notifSnap.docs
        .map((d) => AppNotification.fromJson(d.data()))
        .toList();

    final check = ReminderService.validateReminder(
      senderUserId: actorUserId,
      recipient: recipient,
      groupId: groupId,
      owedAmountMinor: owedAmountMinor,
      existingNotifications: existing,
      now: now,
    );
    if (!check.allowed) {
      throw RepositoryException(check.reason ?? 'Reminder blocked.');
    }

    final group = await getAuthorizedGroup(
      groupId: groupId,
      actorUserId: actorUserId,
    );
    final senderDoc = await _usersCol.doc(actorUserId).get();
    final senderName = senderDoc.exists
        ? (senderDoc.data()!['fullName'] as String? ?? 'A member')
        : 'A member';

    final notif = AppNotification(
      notificationId: _uuid.v4(),
      userId: recipientUserId,
      title: 'Payment reminder: ${group.groupName}',
      message: ReminderService.buildNotificationBody(
        recipient: recipient,
        senderName: senderName,
        groupName: group.groupName,
        amountMinor: owedAmountMinor,
        currencyCode: currencyCode,
      ),
      type: 'reminder',
      groupId: groupId,
      senderUserId: actorUserId,
      createdAt: now ?? DateTime.now(),
    );
    await _notificationsCol.doc(notif.notificationId).set(notif.toJson());
    return notif;
  }

  @override
  Future<void> markNotificationRead(String notificationId) async {
    await _notificationsCol.doc(notificationId).update({'isRead': true});
  }

  @override
  Future<void> markAllNotificationsRead(String userId) async {
    final snap = await _notificationsCol
        .where('userId', isEqualTo: userId)
        .where('isRead', isEqualTo: false)
        .get();
    final batch = db.batch();
    for (final doc in snap.docs) {
      batch.update(doc.reference, {'isRead': true});
    }
    await batch.commit();
  }

  @override
  Future<ReceiptOcrJob> saveOcrJob(ReceiptOcrJob job) async {
    await _ocrCol.doc(job.jobId).set(job.toJson());
    return job;
  }

  @override
  Future<void> resetDemoData() async {
    throw const RepositoryException(
      'Demo reset is only available in Local Offline Mode.',
    );
  }
}
