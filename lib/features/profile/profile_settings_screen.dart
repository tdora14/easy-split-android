import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services/upi_service.dart';
import '../../state/app_providers.dart';

/// S-15: Profile & settings screen covering personal details, default currency,
/// optional UPI ID, notification/quiet-hours preferences, privacy/consent controls,
/// grievance route, and account deletion workflow (SRS FR-01, FR-09, FR-13, §10, TC-15).
class ProfileSettingsScreen extends ConsumerStatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  ConsumerState<ProfileSettingsScreen> createState() =>
      _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends ConsumerState<ProfileSettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  String? _loadedUserId;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  void _syncFromUser(UserProfile user) {
    if (_loadedUserId == user.userId) return;
    _loadedUserId = user.userId;
    _nameCtrl.text = user.fullName;
    _upiCtrl.text = user.upiId ?? '';
  }

  Future<void> _saveBasicProfile(UserProfile user, String currency) async {
    final upi = _upiCtrl.text.trim();
    if (upi.isNotEmpty && !UpiService.isValidUpiId(upi)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid UPI ID format. Example: name@okhdfcbank'),
        ),
      );
      return;
    }
    await ref.read(easySplitProvider.notifier).updateProfile(
          user.copyWith(
            fullName: _nameCtrl.text.trim().isEmpty
                ? user.fullName
                : _nameCtrl.text.trim(),
            upiId: upi.isEmpty ? null : upi,
            clearUpiId: upi.isEmpty,
            defaultCurrency: currency,
          ),
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile settings saved.')),
      );
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Per our Data Retention Policy (SRS §10 & TC-15), your personal details (name, email, phone, UPI ID) will be removed and your session closed, while anonymized group ledger references are retained so existing group balances remain auditable.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: EasySplitTheme.owedRed,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm Deletion'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await ref.read(easySplitProvider.notifier).deleteAccount(
            reasonCtrl.text.trim().isEmpty
                ? 'User requested deletion'
                : reasonCtrl.text.trim(),
          );
    }
  }

  void _showPolicyDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Privacy, Retention & Grievance'),
        content: const SingleChildScrollView(
          child: Text(
            '• Privacy: Only essential profile, expense, and settlement metadata is stored.\n'
            '• Payment Security: Easy Split never collects or stores UPI PINs, card PINs, or bank passwords.\n'
            '• Data Retention: Active group financial audit records are retained for reconciliation; account deletion anonymizes personal identifiers.\n'
            '• Grievance Officer: privacy@easysplit.app (response within 72 hours).\n'
            '• Ads: Non-personalized test ads are used during development; personalized ads require explicit opt-in.',
            style: TextStyle(height: 1.45, fontSize: 13),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final user = state.currentUser;
    if (user == null) return const SizedBox.shrink();
    _syncFromUser(user);

    final prefs = user.preferences;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: EasySplitTheme.brandPrimary,
                        foregroundColor: Colors.white,
                        child: Text(
                          user.initials,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.fullName,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              user.email ?? user.mobileNumber ?? user.userId,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            Text(
                              state.backendLabel,
                              style: const TextStyle(
                                fontSize: 11,
                                color: EasySplitTheme.brandPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _upiCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Personal UPI ID (optional)',
                      hintText: 'name@okhdfcbank',
                      helperText: 'Never enter a UPI PIN or bank password.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: user.defaultCurrency,
                    decoration: const InputDecoration(
                      labelText: 'Default Display Currency',
                    ),
                    items: SupportedCurrencies.all.values
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.code,
                            child: Text('${c.code} (${c.symbol}) — ${c.name}'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _saveBasicProfile(user, v);
                    },
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () =>
                        _saveBasicProfile(user, user.defaultCurrency),
                    child: const Text('Save Profile'),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          const Text(
            'Notifications & Quiet Hours (FR-09)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Enable Notifications & Reminders'),
                  value: prefs.notificationsEnabled,
                  onChanged: (v) => ref
                      .read(easySplitProvider.notifier)
                      .updateProfile(
                        user.copyWith(
                          preferences: prefs.copyWith(notificationsEnabled: v),
                        ),
                      ),
                ),
                SwitchListTile(
                  title: const Text('Show Financial Amounts in Push Text'),
                  subtitle: const Text(
                    'Off by default for lock-screen privacy (SRS §10).',
                  ),
                  value: prefs.includeFinancialDetailsInPush,
                  onChanged: (v) => ref
                      .read(easySplitProvider.notifier)
                      .updateProfile(
                        user.copyWith(
                          preferences: prefs.copyWith(
                            includeFinancialDetailsInPush: v,
                          ),
                        ),
                      ),
                ),
                SwitchListTile(
                  title: Text(
                    'Quiet Hours (${prefs.quietHoursStartHour}:00 – ${prefs.quietHoursEndHour}:00)',
                  ),
                  subtitle: const Text(
                    'Blocks payment reminders during quiet hours.',
                  ),
                  value: prefs.quietHoursEnabled,
                  onChanged: (v) => ref
                      .read(easySplitProvider.notifier)
                      .updateProfile(
                        user.copyWith(
                          preferences: prefs.copyWith(quietHoursEnabled: v),
                        ),
                      ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          const Text(
            'Privacy & Consent Controls (SRS §10)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Receipt OCR Processing Consent'),
                  value: prefs.ocrConsent,
                  onChanged: (v) => ref
                      .read(easySplitProvider.notifier)
                      .updateProfile(
                        user.copyWith(
                          preferences: prefs.copyWith(ocrConsent: v),
                        ),
                      ),
                ),
                SwitchListTile(
                  title: const Text('Anonymous Crash & Usage Analytics'),
                  value: prefs.analyticsConsent,
                  onChanged: (v) => ref
                      .read(easySplitProvider.notifier)
                      .updateProfile(
                        user.copyWith(
                          preferences: prefs.copyWith(analyticsConsent: v),
                        ),
                      ),
                ),
                SwitchListTile(
                  title: const Text('Personalized Advertising Consent'),
                  subtitle: const Text(
                    'Off uses non-personalized AdMob ads only.',
                  ),
                  value: prefs.personalizedAdsConsent,
                  onChanged: (v) => ref
                      .read(easySplitProvider.notifier)
                      .updateProfile(
                        user.copyWith(
                          preferences: prefs.copyWith(
                            personalizedAdsConsent: v,
                          ),
                        ),
                      ),
                ),
                ListTile(
                  leading: const Icon(Icons.policy_outlined),
                  title: const Text('Privacy Policy & Grievance Contact'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _showPolicyDialog,
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: const Text('Reset Demo Data'),
                  subtitle: const Text('Restore seeded sample groups & expenses'),
                  onTap: () async {
                    try {
                      await ref
                          .read(easySplitProvider.notifier)
                          .resetDemoData();
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(e.toString())),
                        );
                      }
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.logout_rounded),
                  title: const Text('Sign Out'),
                  onTap: () => ref.read(easySplitProvider.notifier).logout(),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.delete_forever_outlined,
                    color: EasySplitTheme.owedRed,
                  ),
                  title: const Text(
                    'Delete Account',
                    style: TextStyle(
                      color: EasySplitTheme.owedRed,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    'Anonymizes personal data per retention policy (TC-15)',
                  ),
                  onTap: _confirmDeleteAccount,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
