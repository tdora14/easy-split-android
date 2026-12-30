import 'package:easy_split/core/data/local_easy_split_repository.dart';
import 'package:easy_split/features/profile/profile_settings_screen.dart';
import 'package:easy_split/main.dart';
import 'package:easy_split/state/app_providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Easy Split end-to-end UI flow: S-01 Splash -> Demo Login -> S-03 Home -> S-04 Groups -> S-13 Reports -> S-15 Profile',
    (tester) async {
      final repo = LocalEasySplitRepository(persistToPrefs: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: const EasySplitApp(),
        ),
      );
      await tester.pumpAndSettle();

      // S-01 Splash & Onboarding visible
      expect(find.text('Easy Split'), findsOneWidget);
      expect(find.text('Explore Demo Account (Aarav Sharma)'), findsOneWidget);

      // Tap demo login
      final demoBtn = find.text('Explore Demo Account (Aarav Sharma)');
      await tester.ensureVisible(demoBtn);
      await tester.tap(demoBtn);
      await tester.pumpAndSettle();

      // S-03 Home Dashboard visible
      expect(find.text('Your Groups'), findsOneWidget);
      expect(find.text('Goa Weekend Trip'), findsOneWidget);

      // Navigate to Groups tab (S-04)
      await tester.tap(find.text('Groups'));
      await tester.pumpAndSettle();
      expect(find.text('Create Group'), findsOneWidget);

      // Navigate to Reports tab (S-13)
      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();
      expect(find.text('Reports & Analytics'), findsOneWidget);
      expect(find.text('Spending by Category'), findsOneWidget);

      // Navigate to Profile tab (S-15)
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Profile & Settings'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Delete Account'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ProfileSettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Delete Account'), findsOneWidget);
    },
  );
}
