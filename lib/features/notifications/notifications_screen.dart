import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';

/// S-14: Notifications center showing invitations, expense updates, settlement
/// updates, and payment reminders with read/unread state (SRS FR-09 & §9).
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(easySplitProvider);
    final user = state.currentUser;
    final pendingInvites = state.invitations
        .where(
          (i) =>
              i.status == InvitationStatus.pending &&
              user != null &&
              ((user.email != null &&
                      i.inviteeIdentifier.toLowerCase() ==
                          user.email!.toLowerCase()) ||
                  (user.mobileNumber != null &&
                      i.inviteeIdentifier == user.mobileNumber)),
        )
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (state.unreadNotificationCount > 0)
            TextButton(
              onPressed: () => ref
                  .read(easySplitProvider.notifier)
                  .markAllNotificationsRead(),
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (pendingInvites.isNotEmpty) ...[
            const Text(
              'Pending Invitations',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            const SizedBox(height: 8),
            ...pendingInvites.map(
              (inv) => Card(
                color: const Color(0xFFFFFBEB),
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: const Icon(
                    Icons.group_add_outlined,
                    color: EasySplitTheme.pendingAmber,
                  ),
                  title: const Text('Group Invitation'),
                  subtitle: Text('From ${state.shortName(inv.invitedBy)}'),
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      TextButton(
                        onPressed: () => ref
                            .read(easySplitProvider.notifier)
                            .respondToInvitation(inv.invitationId, false),
                        child: const Text('Reject'),
                      ),
                      FilledButton(
                        onPressed: () => ref
                            .read(easySplitProvider.notifier)
                            .respondToInvitation(inv.invitationId, true),
                        child: const Text('Accept'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (state.notifications.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'You are all caught up! No notifications yet.',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ),
              ),
            )
          else
            ...state.notifications.map((n) {
              final icon = switch (n.type) {
                'reminder' => Icons.notifications_active_outlined,
                'settlement' => Icons.payments_outlined,
                'invitation' => Icons.mail_outline,
                _ => Icons.receipt_long_outlined,
              };
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: n.isRead ? Colors.white : const Color(0xFFF0FDFA),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: EasySplitTheme.brandPrimary
                        .withValues(alpha: n.isRead ? 0.08 : 0.18),
                    child: Icon(icon, color: EasySplitTheme.brandPrimary),
                  ),
                  title: Text(
                    n.title,
                    style: TextStyle(
                      fontWeight: n.isRead ? FontWeight.w600 : FontWeight.w800,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 2),
                      Text(n.message, style: const TextStyle(fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        DateFormat('dd MMM yyyy, HH:mm').format(n.createdAt),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                  trailing: n.isRead
                      ? null
                      : const Icon(
                          Icons.circle,
                          size: 10,
                          color: EasySplitTheme.brandPrimary,
                        ),
                  onTap: () => ref
                      .read(easySplitProvider.notifier)
                      .markNotificationRead(n.notificationId),
                ),
              );
            }),
        ],
      ),
    );
  }
}
