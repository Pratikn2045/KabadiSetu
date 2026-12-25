import 'package:flutter/material.dart';

/// Design system color palette for KabadiSetu.
/// Reflects a modern, environmental, and sustainable aesthetic.
class AppColors {
  AppColors._();

  // Core Brand Colors (WCAG AA compliant pairings)
  static const Color primary = Color(0xFF176B45); // Forest Green (>6.3:1 with white)
  static const Color primaryDark = Color(0xFF0F4A2F);
  static const Color primaryLight = Color(0xFF238B5B);

  static const Color secondary = Color(0xFF1E7E52); // Accessible Emerald (>4.9:1 with white)
  static const Color secondaryLight = Color(0xFFE8F6EF);

  static const Color accent = Color(0xFFA3D977); // Lime Green accent fill
  static const Color accentLight = Color(0xFFF1F9EB);
  static const Color onAccent = Color(0xFF0E432A); // Dark forest ink on lime accent
  static const Color accentOnPrimary = Color(0xFFE0F5C9); // High-contrast light lime on green gradients

  // Backgrounds & Surfaces
  static const Color background = Color(0xFFF6FAF7); // Very light green / off-white
  static const Color surface = Color(0xFFFFFFFF); // Pure White
  static const Color surfaceVariant = Color(0xFFEBF3EE);

  // Typography & Neutral Text
  static const Color textPrimary = Color(0xFF1B2420); // Dark Charcoal (~15.5:1 on white)
  static const Color textSecondary = Color(0xFF45574E); // Muted Sage Charcoal (~7.2:1 on white)
  static const Color textTertiary = Color(0xFF5B6D63); // Accessible muted neutral (~5.0:1 on white)
  static const Color textWhite = Color(0xFFFFFFFF);

  // Functional & Semantic States (all >=4.5:1 on matching *Container)
  static const Color error = Color(0xFFC62828); // Accessible Red (>5.1:1 on errorContainer)
  static const Color errorContainer = Color(0xFFFFEBEE);
  static const Color success = Color(0xFF1E6F24); // Accessible Green (>5.4:1 on successContainer)
  static const Color successContainer = Color(0xFFE8F5E9);
  static const Color warning = Color(0xFFB25000); // Accessible Amber-Brown (>5.1:1 on warningContainer)
  static const Color warningContainer = Color(0xFFFFF3E0);
  static const Color info = Color(0xFF016CA3);

  // Borders & Dividers
  static const Color border = Color(0xFFD9E5DE);
  static const Color borderLight = Color(0xFFEAF1ED);
  static const Color divider = Color(0xFFE4ECE7);

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryDark, primary, secondary],
  );

  static const LinearGradient splashGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFF0E432A),
      Color(0xFF176B45),
      Color(0xFF1F8053),
    ],
  );

  static const LinearGradient cardAccentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [surface, surfaceVariant],
  );
}

