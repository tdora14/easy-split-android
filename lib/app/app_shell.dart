import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/auth/splash_onboarding_screen.dart';
import '../features/dashboard/home_dashboard_screen.dart';
import '../features/groups/group_list_screen.dart';
import '../features/profile/profile_settings_screen.dart';
import '../features/reports/reports_screen.dart';
import '../state/app_providers.dart';

/// Root navigation shell implementing SRS §9.1 recommended bottom navigation:
/// Home, Groups, Activity/Reports, and Profile.
class EasySplitAppShell extends ConsumerStatefulWidget {
  const EasySplitAppShell({super.key});

  @override
  ConsumerState<EasySplitAppShell> createState() => _EasySplitAppShellState();
}

class _EasySplitAppShellState extends ConsumerState<EasySplitAppShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(easySplitProvider.notifier).bootstrap());
  }

  static const _pages = [
    HomeDashboardScreen(),
    GroupListScreen(),
    ReportsScreen(),
    ProfileSettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);

    if (!state.initialized) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('Loading Easy Split...'),
            ],
          ),
        ),
      );
    }

    if (!state.isAuthenticated) {
      return const SplashOnboardingScreen();
    }

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups_rounded),
            label: 'Groups',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Reports',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
