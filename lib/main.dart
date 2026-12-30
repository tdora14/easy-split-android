import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'app/app_shell.dart';
import 'app/theme.dart';
import 'core/services/ad_service.dart';

/// Set via `--dart-define=ENABLE_FIREBASE=true` when google-services.json is bundled.
const bool kEnableFirebase = bool.fromEnvironment(
  'ENABLE_FIREBASE',
  defaultValue: false,
);

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Guard against non-fatal plugin or async errors terminating the UI isolate.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Unhandled platform error: $error');
    return true;
  };

  // Render immediately without blocking on network/SDK initialization.
  runApp(const ProviderScope(child: EasySplitApp()));

  // Initialize optional SDKs asynchronously after the first frame draws.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_initOptionalSdks());
  });
}

Future<void> _initOptionalSdks() async {
  if (kEnableFirebase) {
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Firebase init skipped: $e');
    }
  }
  await AdService.initialize();
}

class EasySplitApp extends StatelessWidget {
  const EasySplitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Easy Split',
      debugShowCheckedModeBanner: false,
      theme: EasySplitTheme.light(),
      home: const EasySplitAppShell(),
    );
  }
}
