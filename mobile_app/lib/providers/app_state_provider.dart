import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../core/utils/local_storage.dart';
import 'notification_provider.dart';

/// App state provider managing current user and onboarding status.
class AppStateProvider extends ChangeNotifier {
  UserModel? _currentUser;
  bool _hasSeenOnboarding = false;
  bool _isLoading = true;

  UserModel? get currentUser => _currentUser;
  bool get hasSeenOnboarding => _hasSeenOnboarding;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _currentUser != null;

  Future<void> initialize() async {
    _isLoading = true;
    _hasSeenOnboarding = await LocalStorage.hasSeenOnboarding();
    _currentUser = AuthService.instance.currentUser;
    await NotificationProvider.instance.syncForUser(
      _currentUser?.isAuthenticated == true ? _currentUser!.id : null,
    );
    _isLoading = false;
    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    _hasSeenOnboarding = true;
    await LocalStorage.setHasSeenOnboarding(true);
    notifyListeners();
  }

  Future<void> setUser(UserModel user) async {
    _currentUser = user;
    await NotificationProvider.instance.syncForUser(
      user.isAuthenticated ? user.id : null,
    );
    notifyListeners();
  }

  Future<void> logout() async {
    NotificationProvider.instance.clearSession();
    await AuthService.instance.signOut();
    _currentUser = null;
    notifyListeners();
  }
}

