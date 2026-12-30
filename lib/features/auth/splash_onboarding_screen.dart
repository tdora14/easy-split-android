import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../state/app_providers.dart';
import 'auth_screen.dart';

/// S-01: Splash and onboarding screen (SRS §9).
class SplashOnboardingScreen extends ConsumerWidget {
  const SplashOnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(easySplitProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 40).clamp(0, double.infinity),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 12),
                      Center(
                        child: Container(
                          width: 84,
                          height: 84,
                          decoration: BoxDecoration(
                            color: EasySplitTheme.brandPrimary,
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: EasySplitTheme.brandPrimary
                                    .withValues(alpha: 0.25),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.call_split_rounded,
                            color: Colors.white,
                            size: 44,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Easy Split',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Split shared expenses with friends, family, and office teams — transparent balances, smart settlements, and UPI hand-off.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const _FeatureRow(
                        icon: Icons.calculate_outlined,
                        title: 'Exact minor-unit splits',
                        subtitle:
                            'Equal, exact, percentage, and share splits down to the last paisa.',
                      ),
                      const SizedBox(height: 12),
                      const _FeatureRow(
                        icon: Icons.account_balance_wallet_outlined,
                        title: 'UPI hand-off & manual settlements',
                        subtitle:
                            'Launch your UPI app safely with explicit confirmation tracking.',
                      ),
                      const SizedBox(height: 12),
                      const _FeatureRow(
                        icon: Icons.receipt_long_outlined,
                        title: 'Receipt OCR & multi-currency',
                        subtitle:
                            'Scan receipts for review and keep fixed exchange-rate history.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.cloud_done_outlined,
                              size: 16,
                              color: EasySplitTheme.brandPrimary,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                state.backendLabel,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF334155),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: state.isLoading
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const AuthScreen(initialRegisterMode: false),
                                ),
                              ),
                        child: const Text('Sign In'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: state.isLoading
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const AuthScreen(initialRegisterMode: true),
                                ),
                              ),
                        child: const Text('Create New Account'),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: state.isLoading
                            ? null
                            : () async {
                                await ref
                                    .read(easySplitProvider.notifier)
                                    .quickDemoLogin();
                              },
                        icon: const Icon(Icons.bolt_rounded, size: 18),
                        label: const Text(
                          'Explore Demo Account (Aarav Sharma)',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: EasySplitTheme.brandPrimary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: EasySplitTheme.brandPrimary, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
