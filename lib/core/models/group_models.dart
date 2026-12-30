// SRS §6 groups, groupMembers, and invitations collections.

enum GroupStatus { active, archived }

enum GroupRole { admin, member }

enum MembershipStatus { invited, active, removed }

enum InvitationStatus { pending, accepted, expired, revoked }

class GroupCategory {
  static const List<String> defaults = [
    'Trip',
    'Home & Flatmates',
    'Friends',
    'Family',
    'Office Team',
    'Event',
    'Other',
  ];
}

class ExpenseGroup {
  const ExpenseGroup({
    required this.groupId,
    required this.groupName,
    this.description,
    required this.category,
    required this.createdBy,
    this.baseCurrency = 'INR',
    required this.createdAt,
    this.status = GroupStatus.active,
  });

  final String groupId;
  final String groupName;
  final String? description;
  final String category;
  final String createdBy;
  final String baseCurrency;
  final DateTime createdAt;
  final GroupStatus status;

  ExpenseGroup copyWith({
    String? groupName,
    String? description,
    String? category,
    String? baseCurrency,
    GroupStatus? status,
  }) {
    return ExpenseGroup(
      groupId: groupId,
      groupName: groupName ?? this.groupName,
      description: description ?? this.description,
      category: category ?? this.category,
      createdBy: createdBy,
      baseCurrency: baseCurrency ?? this.baseCurrency,
      createdAt: createdAt,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toJson() => {
    'groupId': groupId,
    'groupName': groupName,
    'description': description,
    'category': category,
    'createdBy': createdBy,
    'baseCurrency': baseCurrency,
    'createdAt': createdAt.toIso8601String(),
    'status': status.name,
  };

  factory ExpenseGroup.fromJson(Map<String, dynamic> json) {
    return ExpenseGroup(
      groupId: json['groupId'] as String,
      groupName: json['groupName'] as String,
      description: json['description'] as String?,
      category: json['category'] as String? ?? 'Other',
      createdBy: json['createdBy'] as String,
      baseCurrency: json['baseCurrency'] as String? ?? 'INR',
      createdAt: DateTime.parse(json['createdAt'] as String),
      status: GroupStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => GroupStatus.active,
      ),
    );
  }
}

class GroupMember {
  const GroupMember({
    required this.membershipId,
    required this.groupId,
    required this.userId,
    this.role = GroupRole.member,
    required this.joinedAt,
    this.status = MembershipStatus.active,
  });

  final String membershipId;
  final String groupId;
  final String userId;
  final GroupRole role;
  final DateTime joinedAt;
  final MembershipStatus status;

  GroupMember copyWith({
    GroupRole? role,
    MembershipStatus? status,
  }) {
    return GroupMember(
      membershipId: membershipId,
      groupId: groupId,
      userId: userId,
      role: role ?? this.role,
      joinedAt: joinedAt,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toJson() => {
    'membershipId': membershipId,
    'groupId': groupId,
    'userId': userId,
    'role': role.name,
    'joinedAt': joinedAt.toIso8601String(),
    'status': status.name,
  };

  factory GroupMember.fromJson(Map<String, dynamic> json) {
    return GroupMember(
      membershipId: json['membershipId'] as String,
      groupId: json['groupId'] as String,
      userId: json['userId'] as String,
      role: GroupRole.values.firstWhere(
        (e) => e.name == json['role'],
        orElse: () => GroupRole.member,
      ),
      joinedAt: DateTime.parse(json['joinedAt'] as String),
      status: MembershipStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => MembershipStatus.active,
      ),
    );
  }
}

class GroupInvitation {
  const GroupInvitation({
    required this.invitationId,
    required this.groupId,
    required this.invitedBy,
    required this.inviteeIdentifier,
    required this.tokenHash,
    required this.expiresAt,
    this.status = InvitationStatus.pending,
    this.inviteeName,
  });

  final String invitationId;
  final String groupId;
  final String invitedBy;
  final String inviteeIdentifier;
  final String tokenHash;
  final DateTime expiresAt;
  final InvitationStatus status;
  final String? inviteeName;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  GroupInvitation copyWith({
    InvitationStatus? status,
  }) {
    return GroupInvitation(
      invitationId: invitationId,
      groupId: groupId,
      invitedBy: invitedBy,
      inviteeIdentifier: inviteeIdentifier,
      tokenHash: tokenHash,
      expiresAt: expiresAt,
      status: status ?? this.status,
      inviteeName: inviteeName,
    );
  }

  Map<String, dynamic> toJson() => {
    'invitationId': invitationId,
    'groupId': groupId,
    'invitedBy': invitedBy,
    'inviteeIdentifier': inviteeIdentifier,
    'tokenHash': tokenHash,
    'expiresAt': expiresAt.toIso8601String(),
    'status': status.name,
    'inviteeName': inviteeName,
  };

  factory GroupInvitation.fromJson(Map<String, dynamic> json) {
    return GroupInvitation(
      invitationId: json['invitationId'] as String,
      groupId: json['groupId'] as String,
      invitedBy: json['invitedBy'] as String,
      inviteeIdentifier: json['inviteeIdentifier'] as String,
      tokenHash: json['tokenHash'] as String,
      expiresAt: DateTime.parse(json['expiresAt'] as String),
      status: InvitationStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => InvitationStatus.pending,
      ),
      inviteeName: json['inviteeName'] as String?,
    );
  }
}
