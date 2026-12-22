import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';

/// Local storage service for onboarding state and JWT session persistence.
class LocalStorage {
  LocalStorage._();

  static final Map<String, dynamic> _memoryCache = {};

  static Future<void> _setString(String key, String value) async {
    _memoryCache[key] = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } catch (e) {
      debugPrint('LocalStorage _setString($key) fallback: $e');
    }
  }

  static Future<String?> _getString(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = prefs.getString(key);
      if (val != null) {
        _memoryCache[key] = val;
        return val;
      }
    } catch (e) {
      debugPrint('LocalStorage _getString($key) fallback: $e');
    }
    return _memoryCache[key] as String?;
  }

  static Future<void> _remove(String key) async {
    _memoryCache.remove(key);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (e) {
      debugPrint('LocalStorage _remove($key) fallback: $e');
    }
  }

  /// Check whether the user has already viewed the onboarding walkthrough.
  static Future<bool> hasSeenOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getBool(AppConstants.keyHasSeenOnboarding);
      if (value != null) {
        _memoryCache[AppConstants.keyHasSeenOnboarding] = value;
        return value;
      }
    } catch (e) {
      debugPrint('LocalStorage fallback (hasSeenOnboarding): $e');
    }
    return (_memoryCache[AppConstants.keyHasSeenOnboarding] as bool?) ?? false;
  }

  /// Mark onboarding as viewed.
  static Future<void> setHasSeenOnboarding(bool seen) async {
    _memoryCache[AppConstants.keyHasSeenOnboarding] = seen;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.keyHasSeenOnboarding, seen);
    } catch (e) {
      debugPrint('LocalStorage fallback (setHasSeenOnboarding): $e');
    }
  }

  /// Reset onboarding state (useful for testing or profile settings).
  static Future<void> resetOnboarding() async {
    await setHasSeenOnboarding(false);
  }

  /// Persist authenticated session tokens and serialized user profile.
  static Future<void> saveAuthSession({
    required String accessToken,
    required String refreshToken,
    required String userJson,
  }) async {
    await Future.wait([
      _setString(AppConstants.keyAccessToken, accessToken),
      _setString(AppConstants.keyRefreshToken, refreshToken),
      _setString(AppConstants.keyUserJson, userJson),
    ]);
  }

  static Future<String?> getAccessToken() =>
      _getString(AppConstants.keyAccessToken);

  static Future<String?> getRefreshToken() =>
      _getString(AppConstants.keyRefreshToken);

  static Future<String?> getCachedUserJson() =>
      _getString(AppConstants.keyUserJson);

  /// Clear stored authentication tokens and cached user profile.
  static Future<void> clearAuthSession() async {
    await Future.wait([
      _remove(AppConstants.keyAccessToken),
      _remove(AppConstants.keyRefreshToken),
      _remove(AppConstants.keyUserJson),
    ]);
  }
}
