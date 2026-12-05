/// Shared layout, duration, and asset constants.
class AppConstants {
  AppConstants._();

  // Animation Timers
  static const Duration splashDelay = Duration(milliseconds: 2800);
  static const Duration animationFast = Duration(milliseconds: 250);
  static const Duration animationMedium = Duration(milliseconds: 400);
  static const Duration animationSlow = Duration(milliseconds: 700);

  // Spacing & Dimensions
  static const double spacingXs = 4.0;
  static const double spacingSm = 8.0;
  static const double spacingMd = 16.0;
  static const double spacingLg = 24.0;
  static const double spacingXl = 32.0;
  static const double spacingXxl = 48.0;

  // Radii
  static const double radiusSm = 8.0;
  static const double radiusMd = 16.0;
  static const double radiusLg = 20.0;
  static const double radiusXl = 28.0;

  // Storage Keys
  static const String keyHasSeenOnboarding = 'kabadisetu_has_seen_onboarding';
  static const String keyUserRole = 'kabadisetu_user_role';
  static const String keyIsGuest = 'kabadisetu_is_guest';
}

