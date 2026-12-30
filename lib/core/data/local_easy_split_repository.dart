import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../ledger/currency_converter.dart';
import '../ledger/split_calculator.dart';
import '../models/models.dart';
import '../services/reminder_service.dart';
import 'easy_split_repository.dart';

/// Persisted offline-first / demo repository implementing all SRS rules
/// (auth, group RBAC, atomic expense & split validation, idempotent settlements,
/// rate-limited reminders, audit logs, and account deletion).
class LocalEasySplitRepository implements EasySplitRepository {
  LocalEasySplitRepository({this.persistToPrefs = true});

  static const _storageKey = 'easy_split_local_store_v1';
  static const _uuid = Uuid();

  final bool persistToPrefs;

  String? _currentUserId;
  final Map<String, UserProfile> _users = {};
  final Map<String, String> _credentials = {}; // userId -> password/otp hash
  final Map<String, ExpenseGroup> _groups = {};
  final Map<String, List<GroupMember>> _membersByGroup = {};
  final List<GroupInvitation> _invitations = [];
  final Map<String, List<ExpenseRecord>> _expensesByGroup = {};
  final Map<String, List<SettlementRecord>> _settlementsByGroup = {};
  final Map<String, List<AuditLogEntry>> _auditLogsByGroup = {};
  final List<AppNotification> _notifications = [];
  final List<ExchangeRateRecord> _exchangeRates = [];
  final List<ReceiptOcrJob> _ocrJobs = [];

  @override
  String get backendLabel => 'Local Offline Mode (Demo Ready)';

  @override
  Future<void> initialize() async {
    if (persistToPrefs) {
      try {
        final prefs = await SharedPreferences.getInstance().timeout(
          const Duration(seconds: 3),
        );
        final raw = prefs.getString(_storageKey);
        if (raw != null && raw.isNotEmpty) {
          _hydrate(jsonDecode(raw) as Map<String, dynamic>);
          return;
        }
      } catch (_) {
        // Fall through to seed clean demo data.
      }
    }
    _seedInitialData();
    await _persist();
  }

  @override
  Future<void> resetDemoData() async {
    _clearAll();
    _seedInitialData();
    await _persist();
  }

  void _clearAll() {
    _currentUserId = null;
    _users.clear();
    _credentials.clear();
    _groups.clear();
    _membersByGroup.clear();
    _invitations.clear();
    _expensesByGroup.clear();
    _settlementsByGroup.clear();
    _auditLogsByGroup.clear();
    _notifications.clear();
    _exchangeRates.clear();
    _ocrJobs.clear();
  }

  Future<void> _persist() async {
    if (!persistToPrefs) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = {
        'currentUserId': _currentUserId,
        'users': _users.values.map((u) => u.toJson()).toList(),
        'credentials': _credentials,
        'groups': _groups.values.map((g) => g.toJson()).toList(),
        'membersByGroup': _membersByGroup.map(
          (k, v) => MapEntry(k, v.map((m) => m.toJson()).toList()),
        ),
        'invitations': _invitations.map((i) => i.toJson()).toList(),
        'expensesByGroup': _expensesByGroup.map(
          (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
        ),
        'settlementsByGroup': _settlementsByGroup.map(
          (k, v) => MapEntry(k, v.map((s) => s.toJson()).toList()),
        ),
        'auditLogsByGroup': _auditLogsByGroup.map(
          (k, v) => MapEntry(k, v.map((a) => a.toJson()).toList()),
        ),
        'notifications': _notifications.map((n) => n.toJson()).toList(),
        'exchangeRates': _exchangeRates.map((r) => r.toJson()).toList(),
        'ocrJobs': _ocrJobs.map((j) => j.toJson()).toList(),
      };
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (_) {
      // Safe fallback in environments without SharedPreferences plugin.
    }
  }

  void _hydrate(Map<String, dynamic> data) {
    _clearAll();
    _currentUserId = data['currentUserId'] as String?;

    for (final raw in (data['users'] as List<dynamic>? ?? const [])) {
      final user = UserProfile.fromJson(raw as Map<String, dynamic>);
      _users[user.userId] = user;
    }
    final creds = data['credentials'] as Map<String, dynamic>? ?? const {};
    creds.forEach((k, v) => _credentials[k] = v.toString());

    for (final raw in (data['groups'] as List<dynamic>? ?? const [])) {
      final group = ExpenseGroup.fromJson(raw as Map<String, dynamic>);
      _groups[group.groupId] = group;
    }

    final memMap = data['membersByGroup'] as Map<String, dynamic>? ?? const {};
    memMap.forEach((k, v) {
      _membersByGroup[k] = (v as List<dynamic>)
          .map((m) => GroupMember.fromJson(m as Map<String, dynamic>))
          .toList();
    });

    for (final raw in (data['invitations'] as List<dynamic>? ?? const [])) {
      _invitations.add(GroupInvitation.fromJson(raw as Map<String, dynamic>));
    }

    final expMap = data['expensesByGroup'] as Map<String, dynamic>? ?? const {};
    expMap.forEach((k, v) {
      _expensesByGroup[k] = (v as List<dynamic>)
          .map((e) => ExpenseRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    });

    final setMap =
        data['settlementsByGroup'] as Map<String, dynamic>? ?? const {};
    setMap.forEach((k, v) {
      _settlementsByGroup[k] = (v as List<dynamic>)
          .map((s) => SettlementRecord.fromJson(s as Map<String, dynamic>))
          .toList();
    });

    final audMap =
        data['auditLogsByGroup'] as Map<String, dynamic>? ?? const {};
    audMap.forEach((k, v) {
      _auditLogsByGroup[k] = (v as List<dynamic>)
          .map((a) => AuditLogEntry.fromJson(a as Map<String, dynamic>))
          .toList();
    });

    for (final raw in (data['notifications'] as List<dynamic>? ?? const [])) {
      _notifications.add(AppNotification.fromJson(raw as Map<String, dynamic>));
    }
    for (final raw in (data['exchangeRates'] as List<dynamic>? ?? const [])) {
      _exchangeRates.add(
        ExchangeRateRecord.fromJson(raw as Map<String, dynamic>),
      );
    }
    for (final raw in (data['ocrJobs'] as List<dynamic>? ?? const [])) {
      _ocrJobs.add(ReceiptOcrJob.fromJson(raw as Map<String, dynamic>));
    }
  }

  void _seedInitialData() {
    final now = DateTime.now();

    final aarav = UserProfile(
      userId: 'user_aarav',
      fullName: 'Aarav Sharma',
      email: 'aarav@easysplit.demo',
      mobileNumber: '+919876543210',
      upiId: 'aarav.sharma@okhdfcbank',
      defaultCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 60)),
      preferences: const UserPreferences(
        includeFinancialDetailsInPush: true,
        quietHoursEnabled: true,
      ),
    );
    final priya = UserProfile(
      userId: 'user_priya',
      fullName: 'Priya Nair',
      email: 'priya@easysplit.demo',
      mobileNumber: '+919876543211',
      upiId: 'priya.nair@okicici',
      defaultCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 55)),
    );
    final rohan = UserProfile(
      userId: 'user_rohan',
      fullName: 'Rohan Verma',
      email: 'rohan@easysplit.demo',
      mobileNumber: '+919876543212',
      upiId: 'rohanv@ybl',
      defaultCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 50)),
    );
    final sneha = UserProfile(
      userId: 'user_sneha',
      fullName: 'Sneha Kulkarni',
      email: 'sneha@easysplit.demo',
      mobileNumber: '+919876543213',
      upiId: 'snehak@oksbi',
      defaultCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 45)),
    );

    for (final u in [aarav, priya, rohan, sneha]) {
      _users[u.userId] = u;
      _credentials[u.userId] = _hashSecret('123456');
    }

    // Start unauthenticated on Splash/Onboarding, or quick demo sign-in as Aarav.
    _currentUserId = null;

    final goaGroup = ExpenseGroup(
      groupId: 'grp_goa_trip',
      groupName: 'Goa Weekend Trip',
      description: 'Villa, scooty rentals & beach shack dinners',
      category: 'Trip',
      createdBy: aarav.userId,
      baseCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 14)),
    );
    final flatGroup = ExpenseGroup(
      groupId: 'grp_flat_4b',
      groupName: 'Koramangala Flat 4B',
      description: 'Monthly rent, Wi-Fi, electricity & groceries',
      category: 'Home & Flatmates',
      createdBy: priya.userId,
      baseCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 30)),
    );
    final officeGroup = ExpenseGroup(
      groupId: 'grp_office_team',
      groupName: 'Product Team Lunches',
      description: 'Friday lunches and team coffee runs',
      category: 'Office Team',
      createdBy: aarav.userId,
      baseCurrency: 'INR',
      createdAt: now.subtract(const Duration(days: 20)),
    );

    for (final g in [goaGroup, flatGroup, officeGroup]) {
      _groups[g.groupId] = g;
    }

    _membersByGroup[goaGroup.groupId] = [
      GroupMember(
        membershipId: 'mem_1',
        groupId: goaGroup.groupId,
        userId: aarav.userId,
        role: GroupRole.admin,
        joinedAt: goaGroup.createdAt,
      ),
      GroupMember(
        membershipId: 'mem_2',
        groupId: goaGroup.groupId,
        userId: priya.userId,
        role: GroupRole.member,
        joinedAt: goaGroup.createdAt,
      ),
      GroupMember(
        membershipId: 'mem_3',
        groupId: goaGroup.groupId,
        userId: rohan.userId,
        role: GroupRole.member,
        joinedAt: goaGroup.createdAt,
      ),
      GroupMember(
        membershipId: 'mem_4',
        groupId: goaGroup.groupId,
        userId: sneha.userId,
        role: GroupRole.member,
        joinedAt: goaGroup.createdAt,
      ),
    ];

    _membersByGroup[flatGroup.groupId] = [
      GroupMember(
        membershipId: 'mem_5',
        groupId: flatGroup.groupId,
        userId: priya.userId,
        role: GroupRole.admin,
        joinedAt: flatGroup.createdAt,
      ),
      GroupMember(
        membershipId: 'mem_6',
        groupId: flatGroup.groupId,
        userId: aarav.userId,
        role: GroupRole.member,
        joinedAt: flatGroup.createdAt,
      ),
      GroupMember(
        membershipId: 'mem_7',
        groupId: flatGroup.groupId,
        userId: rohan.userId,
        role: GroupRole.member,
        joinedAt: flatGroup.createdAt,
      ),
    ];

    _membersByGroup[officeGroup.groupId] = [
      GroupMember(
        membershipId: 'mem_8',
        groupId: officeGroup.groupId,
        userId: aarav.userId,
        role: GroupRole.admin,
        joinedAt: officeGroup.createdAt,
      ),
      GroupMember(
        membershipId: 'mem_9',
        groupId: officeGroup.groupId,
        userId: sneha.userId,
        role: GroupRole.member,
        joinedAt: officeGroup.createdAt,
      ),
    ];

    // Seed Expenses
    final villaSplit = SplitCalculator.calculate(
      expenseId: 'exp_1',
      totalAmountMinor: 1600000, // ₹16,000.00
      splitType: SplitType.equal,
      participantIds: [aarav.userId, priya.userId, rohan.userId, sneha.userId],
    );
    final shackSplit = SplitCalculator.calculate(
      expenseId: 'exp_2',
      totalAmountMinor: 345000, // ₹3,450.00
      splitType: SplitType.equal,
      participantIds: [aarav.userId, priya.userId, rohan.userId, sneha.userId],
    );
    final usdBookingSnapshot = CurrencyConverter.buildExpenseSnapshot(
      originalAmountMinor: 6000, // $60.00
      originalCurrency: 'USD',
      groupBaseCurrency: 'INR',
    );
    final usdSplit = SplitCalculator.calculate(
      expenseId: 'exp_3',
      totalAmountMinor: 6000,
      splitType: SplitType.equal,
      participantIds: [aarav.userId, priya.userId, rohan.userId],
    );

    _expensesByGroup[goaGroup.groupId] = [
      ExpenseRecord(
        expenseId: 'exp_1',
        groupId: goaGroup.groupId,
        description: 'Candolim Villa 2-Night Booking',
        totalAmountMinor: 1600000,
        currencyCode: 'INR',
        paidBy: aarav.userId,
        category: 'Stay & Rent',
        splitType: SplitType.equal,
        expenseDate: now.subtract(const Duration(days: 5)),
        notes: 'Booked via direct host UPI',
        createdBy: aarav.userId,
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(days: 5)),
        splits: villaSplit.splits,
      ),
      ExpenseRecord(
        expenseId: 'exp_2',
        groupId: goaGroup.groupId,
        description: 'Thalassa Sunset Dinner',
        totalAmountMinor: 345000,
        currencyCode: 'INR',
        paidBy: priya.userId,
        category: 'Food & Dining',
        splitType: SplitType.equal,
        expenseDate: now.subtract(const Duration(days: 4)),
        createdBy: priya.userId,
        createdAt: now.subtract(const Duration(days: 4)),
        updatedAt: now.subtract(const Duration(days: 4)),
        splits: shackSplit.splits,
      ),
      ExpenseRecord(
        expenseId: 'exp_3',
        groupId: goaGroup.groupId,
        description: 'Airport Shuttle Voucher (USD)',
        totalAmountMinor: 6000,
        currencyCode: 'USD',
        paidBy: rohan.userId,
        category: 'Transport & Fuel',
        splitType: SplitType.equal,
        expenseDate: now.subtract(const Duration(days: 3)),
        createdBy: rohan.userId,
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 3)),
        splits: usdSplit.splits,
        conversionSnapshot: usdBookingSnapshot,
      ),
    ];

    final wifiSplit = SplitCalculator.calculate(
      expenseId: 'exp_4',
      totalAmountMinor: 179900, // ₹1,799.00
      splitType: SplitType.equal,
      participantIds: [priya.userId, aarav.userId, rohan.userId],
    );
    final grocerySplit = SplitCalculator.calculate(
      expenseId: 'exp_5',
      totalAmountMinor: 420000, // ₹4,200.00
      splitType: SplitType.percentage,
      participantIds: [priya.userId, aarav.userId, rohan.userId],
      percentageByUser: {
        priya.userId: 40,
        aarav.userId: 35,
        rohan.userId: 25,
      },
    );

    _expensesByGroup[flatGroup.groupId] = [
      ExpenseRecord(
        expenseId: 'exp_4',
        groupId: flatGroup.groupId,
        description: 'ACT Fibernet Monthly Bill',
        totalAmountMinor: 179900,
        currencyCode: 'INR',
        paidBy: priya.userId,
        category: 'Utilities',
        splitType: SplitType.equal,
        expenseDate: now.subtract(const Duration(days: 6)),
        createdBy: priya.userId,
        createdAt: now.subtract(const Duration(days: 6)),
        updatedAt: now.subtract(const Duration(days: 6)),
        splits: wifiSplit.splits,
      ),
      ExpenseRecord(
        expenseId: 'exp_5',
        groupId: flatGroup.groupId,
        description: 'BigBasket Monthly Groceries',
        totalAmountMinor: 420000,
        currencyCode: 'INR',
        paidBy: aarav.userId,
        category: 'Groceries',
        splitType: SplitType.percentage,
        expenseDate: now.subtract(const Duration(days: 2)),
        createdBy: aarav.userId,
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(days: 2)),
        splits: grocerySplit.splits,
      ),
    ];

    final lunchSplit = SplitCalculator.calculate(
      expenseId: 'exp_6',
      totalAmountMinor: 125000, // ₹1,250.00
      splitType: SplitType.equal,
      participantIds: [aarav.userId, sneha.userId],
    );
    _expensesByGroup[officeGroup.groupId] = [
      ExpenseRecord(
        expenseId: 'exp_6',
        groupId: officeGroup.groupId,
        description: 'Third Wave Coffee & Sandwiches',
        totalAmountMinor: 125000,
        currencyCode: 'INR',
        paidBy: sneha.userId,
        category: 'Food & Dining',
        splitType: SplitType.equal,
        expenseDate: now.subtract(const Duration(days: 1)),
        createdBy: sneha.userId,
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
        splits: lunchSplit.splits,
      ),
    ];

    // Seed one confirmed settlement and one pending UPI settlement
    _settlementsByGroup[goaGroup.groupId] = [
      SettlementRecord(
        settlementId: 'set_1',
        groupId: goaGroup.groupId,
        paidBy: sneha.userId,
        paidTo: aarav.userId,
        amountMinor: 200000, // ₹2,000.00 partial confirmed settlement
        currencyCode: 'INR',
        paymentMode: PaymentMode.upi,
        transactionReference: 'UTR436512098712',
        note: 'First part of villa split',
        paymentStatus: PaymentStatus.confirmed,
        idempotencyKey: 'seed_set_1',
        createdAt: now.subtract(const Duration(days: 2)),
        confirmedAt: now.subtract(const Duration(days: 2)),
        recipientUpiId: aarav.upiId,
      ),
      SettlementRecord(
        settlementId: 'set_2',
        groupId: goaGroup.groupId,
        paidBy: rohan.userId,
        paidTo: aarav.userId,
        amountMinor: 150000, // ₹1,500.00 pending UPI confirmation
        currencyCode: 'INR',
        paymentMode: PaymentMode.upi,
        transactionReference: 'UPI-HANDOFF-PENDING',
        note: 'Initiated via UPI app — awaiting recipient confirmation',
        paymentStatus: PaymentStatus.pending,
        idempotencyKey: 'seed_set_2',
        createdAt: now.subtract(const Duration(hours: 6)),
        recipientUpiId: aarav.upiId,
      ),
    ];
    _settlementsByGroup[flatGroup.groupId] = [];
    _settlementsByGroup[officeGroup.groupId] = [];

    // Seed Audit logs
    _auditLogsByGroup[goaGroup.groupId] = [
      AuditLogEntry(
        auditId: 'aud_1',
        groupId: goaGroup.groupId,
        actorUserId: aarav.userId,
        entityType: 'expense',
        entityId: 'exp_1',
        action: 'created',
        afterSnapshot: {'description': 'Candolim Villa 2-Night Booking', 'totalAmountMinor': 1600000},
        createdAt: now.subtract(const Duration(days: 5)),
      ),
      AuditLogEntry(
        auditId: 'aud_2',
        groupId: goaGroup.groupId,
        actorUserId: sneha.userId,
        entityType: 'settlement',
        entityId: 'set_1',
        action: 'confirmed',
        afterSnapshot: {'amountMinor': 200000, 'paymentStatus': 'confirmed'},
        createdAt: now.subtract(const Duration(days: 2)),
      ),
    ];
    _auditLogsByGroup[flatGroup.groupId] = [];
    _auditLogsByGroup[officeGroup.groupId] = [];

    // Seed pending invitation for demo visibility
    _invitations.add(
      GroupInvitation(
        invitationId: 'inv_demo_1',
        groupId: officeGroup.groupId,
        invitedBy: aarav.userId,
        inviteeIdentifier: 'vikram@easysplit.demo',
        inviteeName: 'Vikram Joshi',
        tokenHash: _hashSecret('inv_demo_1'),
        expiresAt: now.add(const Duration(days: 7)),
        status: InvitationStatus.pending,
      ),
    );

    // Seed Notifications
    _notifications.addAll([
      AppNotification(
        notificationId: 'notif_1',
        userId: aarav.userId,
        title: 'Pending UPI settlement to confirm',
        message:
            'Rohan Verma initiated a UPI settlement of ₹1,500.00 in Goa Weekend Trip. Verify your bank statement before confirming.',
        type: 'settlement',
        groupId: goaGroup.groupId,
        senderUserId: rohan.userId,
        createdAt: now.subtract(const Duration(hours: 6)),
      ),
      AppNotification(
        notificationId: 'notif_2',
        userId: aarav.userId,
        title: 'New expense added',
        message:
            'Sneha Kulkarni added "Third Wave Coffee & Sandwiches" in Product Team Lunches.',
        type: 'expense',
        groupId: officeGroup.groupId,
        senderUserId: sneha.userId,
        createdAt: now.subtract(const Duration(days: 1)),
      ),
    ]);

    _exchangeRates.addAll([
      CurrencyConverter.getRate(fromCurrency: 'USD', toCurrency: 'INR'),
      CurrencyConverter.getRate(fromCurrency: 'EUR', toCurrency: 'INR'),
      CurrencyConverter.getRate(fromCurrency: 'GBP', toCurrency: 'INR'),
      CurrencyConverter.getRate(fromCurrency: 'AED', toCurrency: 'INR'),
    ]);
  }

  String _hashSecret(String value) {
    return sha256.convert(utf8.encode(value)).toString();
  }

  bool _isActiveMember(String groupId, String userId) {
    final members = _membersByGroup[groupId] ?? const [];
    return members.any(
      (m) => m.userId == userId && m.status == MembershipStatus.active,
    );
  }

  bool _isGroupAdmin(String groupId, String userId) {
    final members = _membersByGroup[groupId] ?? const [];
    return members.any(
      (m) =>
          m.userId == userId &&
          m.status == MembershipStatus.active &&
          m.role == GroupRole.admin,
    );
  }

  void _requireMember(String groupId, String actorUserId) {
    if (!_groups.containsKey(groupId)) {
      throw const RepositoryException('Group not found.');
    }
    if (!_isActiveMember(groupId, actorUserId)) {
      throw const AuthorizationException(
        'Access denied: you are not an active member of this group.',
      );
    }
  }

  void _requireAdmin(String groupId, String actorUserId) {
    _requireMember(groupId, actorUserId);
    if (!_isGroupAdmin(groupId, actorUserId)) {
      throw const AuthorizationException(
        'Access denied: group admin privileges are required for this action.',
      );
    }
  }

  void _addAudit({
    required String groupId,
    required String actorUserId,
    required String entityType,
    required String entityId,
    required String action,
    Map<String, dynamic>? beforeSnapshot,
    Map<String, dynamic>? afterSnapshot,
  }) {
    final logs = _auditLogsByGroup.putIfAbsent(groupId, () => []);
    logs.insert(
      0,
      AuditLogEntry(
        auditId: _uuid.v4(),
        groupId: groupId,
        actorUserId: actorUserId,
        entityType: entityType,
        entityId: entityId,
        action: action,
        beforeSnapshot: beforeSnapshot,
        afterSnapshot: afterSnapshot,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<AppDataSnapshot> loadSnapshot() async {
    final current = _currentUserId != null ? _users[_currentUserId] : null;
    if (current == null) {
      return AppDataSnapshot(
        currentUser: null,
        usersById: Map.unmodifiable(_users),
        groups: const [],
        membersByGroup: const {},
        invitations: const [],
        expensesByGroup: const {},
        settlementsByGroup: const {},
        auditLogsByGroup: const {},
        notifications: const [],
        exchangeRates: List.unmodifiable(_exchangeRates),
        ocrJobs: const [],
      );
    }

    // Enforce server-side authorization: return only groups where user is an active member.
    final allowedGroups = _groups.values
        .where((g) => _isActiveMember(g.groupId, current.userId))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final allowedIds = allowedGroups.map((g) => g.groupId).toSet();

    final membersByGroup = <String, List<GroupMember>>{};
    final expensesByGroup = <String, List<ExpenseRecord>>{};
    final settlementsByGroup = <String, List<SettlementRecord>>{};
    final auditLogsByGroup = <String, List<AuditLogEntry>>{};

    for (final gid in allowedIds) {
      membersByGroup[gid] = List.unmodifiable(_membersByGroup[gid] ?? const []);
      expensesByGroup[gid] = List.unmodifiable(
        _expensesByGroup[gid] ?? const [],
      );
      settlementsByGroup[gid] = List.unmodifiable(
        _settlementsByGroup[gid] ?? const [],
      );
      auditLogsByGroup[gid] = List.unmodifiable(
        _auditLogsByGroup[gid] ?? const [],
      );
    }

    final myIdentifiers = <String>{
      if (current.email != null) current.email!.toLowerCase(),
      if (current.mobileNumber != null) current.mobileNumber!.toLowerCase(),
    };

    final visibleInvitations = _invitations
        .where(
          (inv) =>
              allowedIds.contains(inv.groupId) ||
              myIdentifiers.contains(inv.inviteeIdentifier.toLowerCase()),
        )
        .toList();

    final myNotifications = _notifications
        .where((n) => n.userId == current.userId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final myOcrJobs = _ocrJobs
        .where((j) => j.userId == current.userId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return AppDataSnapshot(
      currentUser: current,
      usersById: Map.unmodifiable(_users),
      groups: List.unmodifiable(allowedGroups),
      membersByGroup: membersByGroup,
      invitations: List.unmodifiable(visibleInvitations),
      expensesByGroup: expensesByGroup,
      settlementsByGroup: settlementsByGroup,
      auditLogsByGroup: auditLogsByGroup,
      notifications: List.unmodifiable(myNotifications),
      exchangeRates: List.unmodifiable(_exchangeRates),
      ocrJobs: List.unmodifiable(myOcrJobs),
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
    final trimmedName = fullName.trim();
    final normEmail = email?.trim().toLowerCase();
    final normPhone = mobileNumber?.trim();

    if (trimmedName.isEmpty) {
      throw const RepositoryException('Full name is required.');
    }
    if ((normEmail == null || normEmail.isEmpty) &&
        (normPhone == null || normPhone.isEmpty)) {
      throw const RepositoryException(
        'Provide either an email address or a mobile number.',
      );
    }
    if (passwordOrOtp.trim().length < 4) {
      throw const RepositoryException(
        'Password or verification OTP must be at least 4 characters.',
      );
    }

    for (final existing in _users.values) {
      if (existing.accountStatus == AccountStatus.deletionRequested) continue;
      if (normEmail != null &&
          normEmail.isNotEmpty &&
          existing.email?.toLowerCase() == normEmail) {
        throw const RepositoryException(
          'An account with this email already exists.',
        );
      }
      if (normPhone != null &&
          normPhone.isNotEmpty &&
          existing.mobileNumber == normPhone) {
        throw const RepositoryException(
          'An account with this mobile number already exists.',
        );
      }
    }

    final user = UserProfile(
      userId: 'usr_${_uuid.v4().substring(0, 8)}',
      fullName: trimmedName,
      email: (normEmail != null && normEmail.isNotEmpty) ? normEmail : null,
      mobileNumber:
          (normPhone != null && normPhone.isNotEmpty) ? normPhone : null,
      upiId: (upiId != null && upiId.trim().isNotEmpty) ? upiId.trim() : null,
      defaultCurrency: defaultCurrency.toUpperCase(),
      createdAt: DateTime.now(),
    );

    _users[user.userId] = user;
    _credentials[user.userId] = _hashSecret(passwordOrOtp.trim());
    _currentUserId = user.userId;

    // Auto-surface any pending invitations matching this user's email/mobile.
    for (final inv in _invitations) {
      if (inv.status == InvitationStatus.pending &&
          ((user.email != null &&
                  inv.inviteeIdentifier.toLowerCase() == user.email) ||
              (user.mobileNumber != null &&
                  inv.inviteeIdentifier == user.mobileNumber))) {
        _notifications.insert(
          0,
          AppNotification(
            notificationId: _uuid.v4(),
            userId: user.userId,
            title: 'Group invitation received',
            message:
                'You were invited to join "${_groups[inv.groupId]?.groupName ?? 'a group'}".',
            type: 'invitation',
            groupId: inv.groupId,
            senderUserId: inv.invitedBy,
            createdAt: DateTime.now(),
          ),
        );
      }
    }

    await _persist();
    return user;
  }

  @override
  Future<UserProfile> login({
    required String identifier,
    required String passwordOrOtp,
  }) async {
    final norm = identifier.trim().toLowerCase();
    final matched = _users.values.where((u) {
      if (u.accountStatus != AccountStatus.active) return false;
      return (u.email?.toLowerCase() == norm) ||
          (u.mobileNumber?.toLowerCase() == norm);
    }).toList();

    if (matched.isEmpty) {
      throw const RepositoryException(
        'No active account found for that email or mobile number.',
      );
    }

    final user = matched.first;
    final storedHash = _credentials[user.userId];
    if (storedHash != null &&
        storedHash != _hashSecret(passwordOrOtp.trim())) {
      throw const RepositoryException('Invalid password or verification OTP.');
    }

    _currentUserId = user.userId;
    await _persist();
    return user;
  }

  @override
  Future<void> logout() async {
    _currentUserId = null;
    await _persist();
  }

  @override
  Future<String> requestAccountRecovery(String identifier) async {
    final norm = identifier.trim().toLowerCase();
    if (norm.isEmpty) {
      throw const RepositoryException('Enter your registered email or mobile.');
    }
    return 'If an account matches "$identifier", recovery instructions have been sent.';
  }

  @override
  Future<UserProfile> updateProfile(UserProfile updated) async {
    if (!_users.containsKey(updated.userId)) {
      throw const RepositoryException('User profile not found.');
    }
    _users[updated.userId] = updated;
    await _persist();
    return updated;
  }

  @override
  Future<void> deleteAccount({
    required String userId,
    required String reason,
  }) async {
    final existing = _users[userId];
    if (existing == null) {
      throw const RepositoryException('User account not found.');
    }
    // SRS FR-01, §10, TC-15: Anonymize personal identifiers while preserving
    // ledger referential integrity & required financial audit history.
    final anonymized = UserProfile(
      userId: existing.userId,
      fullName: 'Deleted User',
      email: null,
      mobileNumber: null,
      profileImageUrl: null,
      upiId: null,
      defaultCurrency: existing.defaultCurrency,
      createdAt: existing.createdAt,
      accountStatus: AccountStatus.deletionRequested,
      preferences: const UserPreferences(notificationsEnabled: false),
    );
    _users[userId] = anonymized;
    _credentials.remove(userId);

    for (final entry in _membersByGroup.entries) {
      final isMember = entry.value.any((m) => m.userId == userId);
      if (isMember) {
        _addAudit(
          groupId: entry.key,
          actorUserId: userId,
          entityType: 'user',
          entityId: userId,
          action: 'account_deletion_requested',
          afterSnapshot: {'reason': reason, 'status': 'deletionRequested'},
        );
      }
    }

    if (_currentUserId == userId) {
      _currentUserId = null;
    }
    await _persist();
  }

  @override
  Future<ExpenseGroup> getAuthorizedGroup({
    required String groupId,
    required String actorUserId,
  }) async {
    _requireMember(groupId, actorUserId);
    return _groups[groupId]!;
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
    if (groupName.trim().isEmpty) {
      throw const RepositoryException('Group name is required.');
    }
    final now = DateTime.now();
    final group = ExpenseGroup(
      groupId: 'grp_${_uuid.v4().substring(0, 8)}',
      groupName: groupName.trim(),
      description: description?.trim().isEmpty == true ? null : description?.trim(),
      category: category,
      createdBy: actorUserId,
      baseCurrency: baseCurrency.toUpperCase(),
      createdAt: now,
    );

    _groups[group.groupId] = group;
    _membersByGroup[group.groupId] = [
      GroupMember(
        membershipId: _uuid.v4(),
        groupId: group.groupId,
        userId: actorUserId,
        role: GroupRole.admin,
        joinedAt: now,
      ),
    ];
    _expensesByGroup[group.groupId] = [];
    _settlementsByGroup[group.groupId] = [];
    _auditLogsByGroup[group.groupId] = [];

    _addAudit(
      groupId: group.groupId,
      actorUserId: actorUserId,
      entityType: 'group',
      entityId: group.groupId,
      action: 'created',
      afterSnapshot: group.toJson(),
    );

    for (final id in inviteeIdentifiers) {
      if (id.trim().isNotEmpty) {
        await inviteMember(
          actorUserId: actorUserId,
          groupId: group.groupId,
          inviteeIdentifier: id.trim(),
        );
      }
    }

    await _persist();
    return group;
  }

  @override
  Future<ExpenseGroup> updateGroup({
    required String actorUserId,
    required ExpenseGroup updatedGroup,
  }) async {
    _requireAdmin(updatedGroup.groupId, actorUserId);
    final before = _groups[updatedGroup.groupId]!;
    _groups[updatedGroup.groupId] = updatedGroup;
    _addAudit(
      groupId: updatedGroup.groupId,
      actorUserId: actorUserId,
      entityType: 'group',
      entityId: updatedGroup.groupId,
      action: 'updated',
      beforeSnapshot: before.toJson(),
      afterSnapshot: updatedGroup.toJson(),
    );
    await _persist();
    return updatedGroup;
  }

  @override
  Future<ExpenseGroup> archiveGroup({
    required String actorUserId,
    required String groupId,
  }) async {
    _requireAdmin(groupId, actorUserId);
    final before = _groups[groupId]!;
    final archived = before.copyWith(status: GroupStatus.archived);
    _groups[groupId] = archived;
    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'group',
      entityId: groupId,
      action: 'archived',
      beforeSnapshot: {'status': before.status.name},
      afterSnapshot: {'status': archived.status.name},
    );
    await _persist();
    return archived;
  }

  @override
  Future<GroupInvitation> inviteMember({
    required String actorUserId,
    required String groupId,
    required String inviteeIdentifier,
    String? inviteeName,
  }) async {
    _requireAdmin(groupId, actorUserId);
    final norm = inviteeIdentifier.trim();
    if (norm.isEmpty) {
      throw const RepositoryException('Invitee email or mobile is required.');
    }

    final rawToken = _uuid.v4();
    final invitation = GroupInvitation(
      invitationId: 'inv_${_uuid.v4().substring(0, 8)}',
      groupId: groupId,
      invitedBy: actorUserId,
      inviteeIdentifier: norm,
      inviteeName: inviteeName,
      tokenHash: _hashSecret(rawToken),
      expiresAt: DateTime.now().add(const Duration(days: 7)),
      status: InvitationStatus.pending,
    );
    _invitations.insert(0, invitation);

    // Notify existing registered user if they match this identifier.
    final matchedUser = _users.values.where(
      (u) =>
          (u.email?.toLowerCase() == norm.toLowerCase()) ||
          (u.mobileNumber == norm),
    );
    final group = _groups[groupId]!;
    final inviterName = _users[actorUserId]?.fullName ?? 'A member';

    for (final target in matchedUser) {
      _notifications.insert(
        0,
        AppNotification(
          notificationId: _uuid.v4(),
          userId: target.userId,
          title: 'Invited to ${group.groupName}',
          message: '$inviterName invited you to join "${group.groupName}".',
          type: 'invitation',
          groupId: groupId,
          senderUserId: actorUserId,
          createdAt: DateTime.now(),
        ),
      );
    }

    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'invitation',
      entityId: invitation.invitationId,
      action: 'invited',
      afterSnapshot: {'inviteeIdentifier': norm},
    );

    await _persist();
    return invitation;
  }

  @override
  Future<void> respondToInvitation({
    required String actorUserId,
    required String invitationId,
    required bool accept,
  }) async {
    final idx = _invitations.indexWhere((i) => i.invitationId == invitationId);
    if (idx == -1) {
      throw const RepositoryException('Invitation not found.');
    }
    final inv = _invitations[idx];
    if (inv.status != InvitationStatus.pending) {
      throw const RepositoryException('Invitation has already been processed.');
    }
    if (inv.isExpired) {
      _invitations[idx] = inv.copyWith(status: InvitationStatus.expired);
      await _persist();
      throw const RepositoryException('Invitation has expired.');
    }

    _invitations[idx] = inv.copyWith(
      status: accept ? InvitationStatus.accepted : InvitationStatus.revoked,
    );

    if (accept) {
      final members = _membersByGroup.putIfAbsent(inv.groupId, () => []);
      final existingIdx = members.indexWhere((m) => m.userId == actorUserId);
      if (existingIdx >= 0) {
        members[existingIdx] = members[existingIdx].copyWith(
          status: MembershipStatus.active,
        );
      } else {
        members.add(
          GroupMember(
            membershipId: _uuid.v4(),
            groupId: inv.groupId,
            userId: actorUserId,
            role: GroupRole.member,
            joinedAt: DateTime.now(),
          ),
        );
      }
      _addAudit(
        groupId: inv.groupId,
        actorUserId: actorUserId,
        entityType: 'membership',
        entityId: actorUserId,
        action: 'invitation_accepted',
      );
    } else {
      _addAudit(
        groupId: inv.groupId,
        actorUserId: actorUserId,
        entityType: 'invitation',
        entityId: inv.invitationId,
        action: 'invitation_rejected',
      );
    }

    await _persist();
  }

  @override
  Future<void> updateMemberRole({
    required String actorUserId,
    required String groupId,
    required String targetUserId,
    required GroupRole newRole,
  }) async {
    _requireAdmin(groupId, actorUserId);
    final members = _membersByGroup[groupId] ?? [];
    final idx = members.indexWhere((m) => m.userId == targetUserId);
    if (idx == -1) {
      throw const RepositoryException('Member not found in group.');
    }
    final beforeRole = members[idx].role;
    members[idx] = members[idx].copyWith(role: newRole);
    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'membership',
      entityId: targetUserId,
      action: 'role_changed',
      beforeSnapshot: {'role': beforeRole.name},
      afterSnapshot: {'role': newRole.name},
    );
    await _persist();
  }

  @override
  Future<void> removeMember({
    required String actorUserId,
    required String groupId,
    required String targetUserId,
  }) async {
    _requireAdmin(groupId, actorUserId);
    final members = _membersByGroup[groupId] ?? [];
    final idx = members.indexWhere((m) => m.userId == targetUserId);
    if (idx == -1) {
      throw const RepositoryException('Member not found.');
    }
    members[idx] = members[idx].copyWith(status: MembershipStatus.removed);
    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'membership',
      entityId: targetUserId,
      action: 'member_removed',
    );
    await _persist();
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
    _requireMember(groupId, actorUserId);
    final group = _groups[groupId]!;
    if (group.status == GroupStatus.archived) {
      throw const RepositoryException(
        'Cannot add expenses to an archived group.',
      );
    }
    if (description.trim().isEmpty) {
      throw const RepositoryException('Expense description is required.');
    }
    if (!_isActiveMember(groupId, paidBy)) {
      throw const RepositoryException('Payer must be an active group member.');
    }
    for (final pid in participantIds) {
      if (!_isActiveMember(groupId, pid)) {
        throw const RepositoryException(
          'All split participants must be active group members.',
        );
      }
    }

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

    CurrencyConversionSnapshot? snapshot;
    if (currencyCode.toUpperCase() != group.baseCurrency.toUpperCase()) {
      snapshot = CurrencyConverter.buildExpenseSnapshot(
        originalAmountMinor: totalAmountMinor,
        originalCurrency: currencyCode,
        groupBaseCurrency: group.baseCurrency,
        explicitRate: explicitRate,
        customRates: _exchangeRates,
      );
    }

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
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      createdBy: actorUserId,
      createdAt: now,
      updatedAt: now,
      updatedBy: actorUserId,
      status: ExpenseStatus.active,
      splits: splitResult.splits,
      conversionSnapshot: snapshot,
    );

    _expensesByGroup.putIfAbsent(groupId, () => []).insert(0, record);

    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'expense',
      entityId: record.expenseId,
      action: 'created',
      afterSnapshot: {
        'description': record.description,
        'totalAmountMinor': record.totalAmountMinor,
        'currencyCode': record.currencyCode,
        'splitType': record.splitType.name,
      },
    );

    // Notify other active group members (respecting privacy preference).
    final actorName = _users[actorUserId]?.fullName ?? 'A member';
    for (final member in _membersByGroup[groupId] ?? const <GroupMember>[]) {
      if (member.status != MembershipStatus.active ||
          member.userId == actorUserId) {
        continue;
      }
      final target = _users[member.userId];
      if (target == null || !target.preferences.notificationsEnabled) continue;
      final msg = target.preferences.includeFinancialDetailsInPush
          ? '$actorName added "${record.description}" (${SupportedCurrencies.formatMinor(record.totalAmountMinor, record.currencyCode)}) in ${group.groupName}.'
          : '$actorName added a new expense in ${group.groupName}.';
      _notifications.insert(
        0,
        AppNotification(
          notificationId: _uuid.v4(),
          userId: target.userId,
          title: 'New expense in ${group.groupName}',
          message: msg,
          type: 'expense',
          groupId: groupId,
          senderUserId: actorUserId,
          createdAt: now,
        ),
      );
    }

    await _persist();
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
    _requireMember(groupId, actorUserId);
    final list = _expensesByGroup[groupId] ?? [];
    final idx = list.indexWhere((e) => e.expenseId == expenseId);
    if (idx == -1) {
      throw const RepositoryException('Expense not found.');
    }
    final before = list[idx];
    if (before.createdBy != actorUserId && !_isGroupAdmin(groupId, actorUserId)) {
      throw const AuthorizationException(
        'Only the expense creator or a group admin can edit this expense.',
      );
    }
    if (before.isVoided) {
      throw const RepositoryException('Voided expenses cannot be edited.');
    }

    final splitResult = SplitCalculator.calculate(
      expenseId: expenseId,
      totalAmountMinor: totalAmountMinor,
      splitType: splitType,
      participantIds: participantIds,
      exactMinorByUser: exactMinorByUser,
      percentageByUser: percentageByUser,
      sharesByUser: sharesByUser,
    );

    final group = _groups[groupId]!;
    CurrencyConversionSnapshot? snapshot = before.conversionSnapshot;
    if (currencyCode.toUpperCase() != group.baseCurrency.toUpperCase()) {
      // Preserve historical rate unless currency changed (SRS §7.6).
      if (before.currencyCode.toUpperCase() == currencyCode.toUpperCase() &&
          before.conversionSnapshot != null) {
        final rate = before.conversionSnapshot!.conversionRate;
        snapshot = CurrencyConversionSnapshot(
          baseCurrency: group.baseCurrency,
          conversionRate: rate,
          convertedTotalMinor: CurrencyConverter.convertMinor(
            amountMinor: totalAmountMinor,
            fromCurrency: currencyCode,
            toCurrency: group.baseCurrency,
            rate: rate,
          ),
          rateEffectiveAt: before.conversionSnapshot!.rateEffectiveAt,
          rateSource: before.conversionSnapshot!.rateSource,
        );
      } else {
        snapshot = CurrencyConverter.buildExpenseSnapshot(
          originalAmountMinor: totalAmountMinor,
          originalCurrency: currencyCode,
          groupBaseCurrency: group.baseCurrency,
          customRates: _exchangeRates,
        );
      }
    } else {
      snapshot = null;
    }

    final updated = before.copyWith(
      description: description.trim(),
      totalAmountMinor: totalAmountMinor,
      currencyCode: currencyCode.toUpperCase(),
      paidBy: paidBy,
      category: category,
      splitType: splitType,
      expenseDate: expenseDate,
      receiptUrl: receiptUrl ?? before.receiptUrl,
      notes: notes,
      updatedAt: DateTime.now(),
      updatedBy: actorUserId,
      splits: splitResult.splits,
      conversionSnapshot: snapshot,
    );

    list[idx] = updated;

    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'expense',
      entityId: expenseId,
      action: 'edited',
      beforeSnapshot: {
        'description': before.description,
        'totalAmountMinor': before.totalAmountMinor,
        'currencyCode': before.currencyCode,
      },
      afterSnapshot: {
        'description': updated.description,
        'totalAmountMinor': updated.totalAmountMinor,
        'currencyCode': updated.currencyCode,
      },
    );

    await _persist();
    return updated;
  }

  @override
  Future<ExpenseRecord> voidExpense({
    required String actorUserId,
    required String groupId,
    required String expenseId,
    String? reason,
  }) async {
    _requireMember(groupId, actorUserId);
    final list = _expensesByGroup[groupId] ?? [];
    final idx = list.indexWhere((e) => e.expenseId == expenseId);
    if (idx == -1) {
      throw const RepositoryException('Expense not found.');
    }
    final before = list[idx];
    if (before.createdBy != actorUserId && !_isGroupAdmin(groupId, actorUserId)) {
      throw const AuthorizationException(
        'Only the expense creator or a group admin can void this expense.',
      );
    }

    final voided = before.copyWith(
      status: ExpenseStatus.voided,
      updatedAt: DateTime.now(),
      updatedBy: actorUserId,
    );
    list[idx] = voided;

    // SRS FR-14 & TC-05: Preserve audit history when voided.
    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'expense',
      entityId: expenseId,
      action: 'voided',
      beforeSnapshot: {
        'status': before.status.name,
        'totalAmountMinor': before.totalAmountMinor,
      },
      afterSnapshot: {
        'status': voided.status.name,
        'reason': reason ?? 'Voided by user',
      },
    );

    await _persist();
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
    _requireMember(groupId, actorUserId);
    if (amountMinor <= 0) {
      throw const RepositoryException('Settlement amount must be positive.');
    }
    if (paidBy == paidTo) {
      throw const RepositoryException('Payer and recipient must be different.');
    }
    if (idempotencyKey.trim().isEmpty) {
      throw const RepositoryException('Idempotency key is required.');
    }

    final existingList = _settlementsByGroup.putIfAbsent(groupId, () => []);
    // SRS FR-06, §7.7, TC-08: Prevent duplicate settlement submissions via idempotencyKey.
    final duplicate = existingList.where(
      (s) => s.idempotencyKey == idempotencyKey,
    );
    if (duplicate.isNotEmpty) {
      return duplicate.first;
    }

    // SRS FR-07 & §10: UPI hand-off must NEVER be marked confirmed automatically.
    final effectiveStatus =
        (paymentMode == PaymentMode.upi)
            ? PaymentStatus.pending
            : (confirmImmediately
                ? PaymentStatus.confirmed
                : PaymentStatus.pending);

    final group = _groups[groupId]!;
    String? targetCurrency;
    int? targetAmountMinor;
    double? conversionRate;
    DateTime? rateEffectiveAt;

    if (currencyCode.toUpperCase() != group.baseCurrency.toUpperCase()) {
      final rate = CurrencyConverter.getRate(
        fromCurrency: currencyCode,
        toCurrency: group.baseCurrency,
        customRates: _exchangeRates,
      );
      targetCurrency = group.baseCurrency;
      conversionRate = rate.conversionRate;
      rateEffectiveAt = rate.effectiveAt;
      targetAmountMinor = CurrencyConverter.convertMinor(
        amountMinor: amountMinor,
        fromCurrency: currencyCode,
        toCurrency: group.baseCurrency,
        rate: rate.conversionRate,
      );
    }

    final now = DateTime.now();
    final record = SettlementRecord(
      settlementId: 'set_${_uuid.v4().substring(0, 8)}',
      groupId: groupId,
      paidBy: paidBy,
      paidTo: paidTo,
      amountMinor: amountMinor,
      currencyCode: currencyCode.toUpperCase(),
      paymentMode: paymentMode,
      transactionReference: transactionReference?.trim().isEmpty == true
          ? null
          : transactionReference?.trim(),
      note: note?.trim().isEmpty == true ? null : note?.trim(),
      paymentStatus: effectiveStatus,
      idempotencyKey: idempotencyKey,
      createdAt: now,
      confirmedAt: effectiveStatus == PaymentStatus.confirmed ? now : null,
      targetCurrencyCode: targetCurrency,
      targetAmountMinor: targetAmountMinor,
      conversionRate: conversionRate,
      rateEffectiveAt: rateEffectiveAt,
      recipientUpiId: recipientUpiId,
    );

    existingList.insert(0, record);

    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'settlement',
      entityId: record.settlementId,
      action: 'recorded_${record.paymentStatus.name}',
      afterSnapshot: {
        'paidBy': paidBy,
        'paidTo': paidTo,
        'amountMinor': amountMinor,
        'paymentMode': paymentMode.name,
        'paymentStatus': record.paymentStatus.name,
      },
    );

    // Notify recipient if another user recorded the settlement.
    final recipient = _users[paidTo];
    if (recipient != null &&
        recipient.userId != actorUserId &&
        recipient.preferences.notificationsEnabled) {
      final payerName = _users[paidBy]?.fullName ?? 'A member';
      final msg = recipient.preferences.includeFinancialDetailsInPush
          ? '$payerName recorded a ${paymentMode.name.toUpperCase()} settlement of ${SupportedCurrencies.formatMinor(amountMinor, currencyCode)} (${effectiveStatus.name}).'
          : '$payerName recorded a settlement in ${group.groupName}. Open Easy Split to review.';
      _notifications.insert(
        0,
        AppNotification(
          notificationId: _uuid.v4(),
          userId: recipient.userId,
          title: 'Settlement ${effectiveStatus.name} in ${group.groupName}',
          message: msg,
          type: 'settlement',
          groupId: groupId,
          senderUserId: actorUserId,
          createdAt: now,
        ),
      );
    }

    await _persist();
    return record;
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
    _requireMember(groupId, actorUserId);
    final list = _settlementsByGroup[groupId] ?? [];
    final idx = list.indexWhere((s) => s.settlementId == settlementId);
    if (idx == -1) {
      throw const RepositoryException('Settlement record not found.');
    }
    final before = list[idx];

    final isParticipant =
        actorUserId == before.paidBy || actorUserId == before.paidTo;
    if (!isParticipant && !_isGroupAdmin(groupId, actorUserId)) {
      throw const AuthorizationException(
        'Only involved members or a group admin can update settlement status.',
      );
    }

    final updated = before.copyWith(
      paymentStatus: newStatus,
      transactionReference: transactionReference ?? before.transactionReference,
      note: note ?? before.note,
      confirmedAt: newStatus == PaymentStatus.confirmed
          ? DateTime.now()
          : before.confirmedAt,
    );
    list[idx] = updated;

    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'settlement',
      entityId: settlementId,
      action: 'status_${newStatus.name}',
      beforeSnapshot: {'paymentStatus': before.paymentStatus.name},
      afterSnapshot: {
        'paymentStatus': updated.paymentStatus.name,
        'transactionReference': updated.transactionReference,
      },
    );

    await _persist();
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
    _requireMember(groupId, actorUserId);
    if (!_isActiveMember(groupId, recipientUserId)) {
      throw const AuthorizationException(
        'Recipient is not an active member of this group.',
      );
    }
    final recipient = _users[recipientUserId];
    if (recipient == null) {
      throw const RepositoryException('Recipient not found.');
    }

    final check = ReminderService.validateReminder(
      senderUserId: actorUserId,
      recipient: recipient,
      groupId: groupId,
      owedAmountMinor: owedAmountMinor,
      existingNotifications: _notifications,
      now: now,
    );
    if (!check.allowed) {
      throw RepositoryException(check.reason ?? 'Reminder blocked by policy.');
    }

    final group = _groups[groupId]!;
    final senderName = _users[actorUserId]?.fullName ?? 'A group member';
    final body = ReminderService.buildNotificationBody(
      recipient: recipient,
      senderName: senderName,
      groupName: group.groupName,
      amountMinor: owedAmountMinor,
      currencyCode: currencyCode,
    );

    final notification = AppNotification(
      notificationId: _uuid.v4(),
      userId: recipient.userId,
      title: 'Payment reminder: ${group.groupName}',
      message: body,
      type: 'reminder',
      groupId: groupId,
      senderUserId: actorUserId,
      createdAt: now ?? DateTime.now(),
    );

    _notifications.insert(0, notification);
    _addAudit(
      groupId: groupId,
      actorUserId: actorUserId,
      entityType: 'reminder',
      entityId: notification.notificationId,
      action: 'sent',
      afterSnapshot: {'recipientUserId': recipientUserId},
    );

    await _persist();
    return notification;
  }

  @override
  Future<void> markNotificationRead(String notificationId) async {
    final idx = _notifications.indexWhere(
      (n) => n.notificationId == notificationId,
    );
    if (idx != -1) {
      _notifications[idx] = _notifications[idx].copyWith(isRead: true);
      await _persist();
    }
  }

  @override
  Future<void> markAllNotificationsRead(String userId) async {
    for (var i = 0; i < _notifications.length; i++) {
      if (_notifications[i].userId == userId && !_notifications[i].isRead) {
        _notifications[i] = _notifications[i].copyWith(isRead: true);
      }
    }
    await _persist();
  }

  @override
  Future<ReceiptOcrJob> saveOcrJob(ReceiptOcrJob job) async {
    _ocrJobs.insert(0, job);
    await _persist();
    return job;
  }
}
