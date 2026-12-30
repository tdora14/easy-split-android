import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app_shell.dart';
import 'app/theme.dart';
import 'core/services/ad_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Attempt optional Firebase bootstrap if google-services.json / options exist.
  // When absent, Easy Split runs seamlessly in Local Offline / Demo Mode.
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Expected when google-services.json is not yet supplied.
  }

  // Initialize AdMob SDK with official test IDs (SRS FR-13 & §10).
  await AdService.initialize();

  runApp(const ProviderScope(child: EasySplitApp()));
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
