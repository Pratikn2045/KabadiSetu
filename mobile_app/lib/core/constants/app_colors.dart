import 'package:flutter/material.dart';

/// Design system color palette for KabadiSetu.
/// Reflects a modern, environmental, and sustainable aesthetic.
class AppColors {
  AppColors._();

  // Core Brand Colors
  static const Color primary = Color(0xFF176B45); // Forest Green
  static const Color primaryDark = Color(0xFF0F4A2F);
  static const Color primaryLight = Color(0xFF238B5B);

  static const Color secondary = Color(0xFF2E9D68); // Emerald
  static const Color secondaryLight = Color(0xFFE8F6EF);

  static const Color accent = Color(0xFFA3D977); // Lime Green
  static const Color accentLight = Color(0xFFF1F9EB);

  // Backgrounds & Surfaces
  static const Color background = Color(0xFFF6FAF7); // Very light green / off-white
  static const Color surface = Color(0xFFFFFFFF); // Pure White
  static const Color surfaceVariant = Color(0xFFEBF3EE);

  // Typography & Neutral Text
  static const Color textPrimary = Color(0xFF1B2420); // Dark Charcoal
  static const Color textSecondary = Color(0xFF506359); // Muted Sage Charcoal
  static const Color textTertiary = Color(0xFF8A9C92); // Light Gray-Green
  static const Color textWhite = Color(0xFFFFFFFF);

  // Functional & Semantic States
  static const Color error = Color(0xFFD32F2F); // Red
  static const Color errorContainer = Color(0xFFFFEBEE);
  static const Color success = Color(0xFF2E7D32);
  static const Color successContainer = Color(0xFFE8F5E9);
  static const Color warning = Color(0xFFF57C00);
  static const Color warningContainer = Color(0xFFFFF3E0);
  static const Color info = Color(0xFF0288D1);

  // Borders & Dividers
  static const Color border = Color(0xFFD9E5DE);
  static const Color borderLight = Color(0xFFEAF1ED);
  static const Color divider = Color(0xFFE4ECE7);

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primary, secondary],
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

