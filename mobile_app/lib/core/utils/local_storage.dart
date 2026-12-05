import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';

/// Local storage service for caching onboarding states and user preferences.
class LocalStorage {
  LocalStorage._();

  static final Map<String, dynamic> _memoryCache = {};

  /// Check whether the user has already viewed the onboarding walkthrough.
  static Future<bool> hasSeenOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(AppConstants.keyHasSeenOnboarding) ?? false;
    } catch (e) {
      debugPrint('LocalStorage read fallback (using memory cache): $e');
      return _memoryCache[AppConstants.keyHasSeenOnboarding] as bool? ?? false;
    }
  }

  /// Mark onboarding as completed.
  static Future<void> setHasSeenOnboarding(bool value) async {
    _memoryCache[AppConstants.keyHasSeenOnboarding] = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.keyHasSeenOnboarding, value);
    } catch (e) {
      debugPrint('LocalStorage write fallback (cached in memory): $e');
    }
  }

  /// Reset onboarding state (useful for testing or profile settings).
  static Future<void> resetOnboarding() async {
    await setHasSeenOnboarding(false);
  }
}

