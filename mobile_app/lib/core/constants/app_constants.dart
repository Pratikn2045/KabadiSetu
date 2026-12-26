/// Shared layout, duration, and asset constants.
class AppConstants {
  AppConstants._();

  // Animation Timers
  static const Duration splashDelay = Duration(milliseconds: 2600);
  static const Duration animationFast = Duration(milliseconds: 180);
  static const Duration animationStandard = Duration(milliseconds: 280);
  static const Duration animationMedium = Duration(milliseconds: 400);
  static const Duration animationSlow = Duration(milliseconds: 700);

  // Layout & Accessibility Metrics
  static const double desktopMaxWidth = 1360.0;
  static const double tabletMaxWidth = 960.0;
  static const double minTouchTarget = 48.0;
  static const double floatingOverlayBottomClearance = 88.0;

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
  static const String keyAccessToken = 'kabadisetu_access_token';
  static const String keyRefreshToken = 'kabadisetu_refresh_token';
  static const String keyUserJson = 'kabadisetu_user_json';

  // Backend API Configuration (override at build/run time via --dart-define=API_BASE_URL=...)
  // Local dev defaults to port 8001 (port 8000 is commonly reserved on Windows systems).
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8001',
  );
  static const String apiV1Prefix = '/api/v1';
  static const Duration apiTimeout = Duration(seconds: 10);
  static const Duration visionDetectTimeout = Duration(seconds: 45);

  // Configurable map tile provider (override via --dart-define=MAP_TILE_URL=...)
  static const String mapTileUrlTemplate = String.fromEnvironment(
    'MAP_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );
  static const String mapTileAttribution = String.fromEnvironment(
    'MAP_TILE_ATTRIBUTION',
    defaultValue: '© OpenStreetMap contributors',
  );
  static const String mapUserAgentPackageName = 'com.kabadisetu.mobile_app';

  /// Strips trailing slashes/whitespace from any configured API base URL.
  static String normalizeBaseUrl(String rawUrl) =>
      rawUrl.trim().replaceAll(RegExp(r'/+$'), '');

  /// Effective normalized backend base URL resolved from `--dart-define=API_BASE_URL`.
  static String get effectiveApiBaseUrl => normalizeBaseUrl(apiBaseUrl);

  /// Builds a consistent `/api/v1/...` URI using [effectiveApiBaseUrl] (or [baseUrl] override).
  static Uri apiV1Uri(String relativePath, {String? baseUrl}) {
    final resolvedBase =
        baseUrl != null ? normalizeBaseUrl(baseUrl) : effectiveApiBaseUrl;
    final cleanPath =
        relativePath.startsWith('/') ? relativePath : '/$relativePath';
    return Uri.parse('$resolvedBase$apiV1Prefix$cleanPath');
  }
}

