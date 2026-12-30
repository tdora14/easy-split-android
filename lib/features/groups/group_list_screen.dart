import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import '../ads/non_obstructive_banner_ad.dart';
import 'create_edit_group_screen.dart';
import 'group_details_screen.dart';

/// S-04: Group list screen with search, balance summary, member counts,
/// create group button, and invitation status (SRS FR-02 & §9).
class GroupListScreen extends ConsumerStatefulWidget {
  const GroupListScreen({super.key});

  @override
  ConsumerState<GroupListScreen> createState() => _GroupListScreenState();
}

class _GroupListScreenState extends ConsumerState<GroupListScreen> {
  String _search = '';
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final uid = state.currentUser?.userId ?? '';

    final filtered = state.groups.where((g) {
      if (!_showArchived && g.status == GroupStatus.archived) return false;
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return g.groupName.toLowerCase().contains(q) ||
          g.category.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Groups'),
        actions: [
          FilterChip(
            label: const Text('Archived'),
            selected: _showArchived,
            onSelected: (v) => setState(() => _showArchived = v),
          ),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const CreateEditGroupScreen()),
        ),
        icon: const Icon(Icons.group_add_rounded),
        label: const Text('Create Group'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search groups by name or category...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(Icons.folder_open_outlined, size: 40, color: Color(0xFF94A3B8)),
                    SizedBox(height: 8),
                    Text(
                      'No matching groups found',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            )
          else
            ...filtered.map((group) {
              final ledger = state.ledgerForGroup(group.groupId);
              final myBal = ledger.memberBalances[uid]?.netBalanceMinor ?? 0;
              final activeMembers = (state.membersByGroup[group.groupId] ?? const [])
                  .where((m) => m.status == MembershipStatus.active)
                  .length;
              final pendingInvCount = state.invitations
                  .where(
                    (i) =>
                        i.groupId == group.groupId &&
                        i.status == InvitationStatus.pending,
                  )
                  .length;

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => GroupDetailsScreen(groupId: group.groupId),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                group.groupName,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (group.status == GroupStatus.archived)
                              const Chip(
                                label: Text('Archived', style: TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                              )
                            else
                              BalanceBadge(
                                amountMinor: myBal,
                                formattedAmount: SupportedCurrencies.formatMinor(
                                  myBal.abs(),
                                  group.baseCurrency,
                                ),
                                compact: true,
                              ),
                          ],
                        ),
                        if (group.description != null &&
                            group.description!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            group.description!,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _MetaPill(icon: Icons.category_outlined, text: group.category),
                            _MetaPill(
                              icon: Icons.people_outline,
                              text: '$activeMembers members',
                            ),
                            _MetaPill(
                              icon: Icons.payments_outlined,
                              text:
                                  'Total ${SupportedCurrencies.formatMinor(ledger.totalGroupSpendMinor, group.baseCurrency)}',
                            ),
                            if (pendingInvCount > 0)
                              _MetaPill(
                                icon: Icons.mark_email_unread_outlined,
                                text: '$pendingInvCount pending invite${pendingInvCount > 1 ? 's' : ''}',
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          const SizedBox(height: 12),
          const NonObstructiveBannerAd(placementLabel: 'Groups'),
        ],
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: const Color(0xFF64748B)),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
        ),
      ],
    );
  }
}
