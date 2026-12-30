import 'package:material_ui/material_ui.dart';

/// Easy Split Material 3 theme (SRS §9.2, NFR-05, NFR-11).
/// High-contrast semantic colors paired with explicit labels & icons so status
/// never relies on color alone.
class EasySplitTheme {
  static const Color brandPrimary = Color(0xFF0F766E); // Deep Teal
  static const Color brandSecondary = Color(0xFF0284C7); // Crisp Azure
  static const Color receivableGreen = Color(0xFF15803D);
  static const Color owedRed = Color(0xFFB91C1C);
  static const Color pendingAmber = Color(0xFFB45309);
  static const Color neutralSlate = Color(0xFF475569);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: brandPrimary,
      brightness: Brightness.light,
      primary: brandPrimary,
      secondary: brandSecondary,
      surface: const Color(0xFFF8FAFC),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF3F6F6),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brandPrimary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

/// Accessible balance pill that always displays an explicit direction label
/// ("Gets back" / "Owes" / "Settled") and icon — never color alone (SRS §9.2).
class BalanceBadge extends StatelessWidget {
  const BalanceBadge({
    super.key,
    required this.amountMinor,
    required this.formattedAmount,
    this.compact = false,
  });

  final int amountMinor;
  final String formattedAmount;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color color;
    final IconData icon;
    final String label;

    if (amountMinor > 0) {
      color = EasySplitTheme.receivableGreen;
      icon = Icons.arrow_downward_rounded;
      label = compact ? 'Gets $formattedAmount' : 'You are owed $formattedAmount';
    } else if (amountMinor < 0) {
      color = EasySplitTheme.owedRed;
      icon = Icons.arrow_upward_rounded;
      label = compact ? 'Owes $formattedAmount' : 'You owe $formattedAmount';
    } else {
      color = EasySplitTheme.neutralSlate;
      icon = Icons.check_circle_outline_rounded;
      label = 'Settled up';
    }

    return Semantics(
      label: label,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 14 : 16, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 12 : 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
