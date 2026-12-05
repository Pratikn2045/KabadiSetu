import 'package:flutter/foundation.dart';
import '../models/user_model.dart';

/// Authentication service abstraction.
/// Note: In Phase 2A, this is a clean UI-ready stub and not connected to live backend.
class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  UserModel? _currentUser;
  UserModel? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;

  /// Simulated sign-in for UI demonstration
  Future<UserModel> signIn({
    required String emailOrPhone,
    required String password,
    UserRole role = UserRole.citizen,
  }) async {
    // Artificial slight delay to simulate network latency
    await Future.delayed(const Duration(milliseconds: 600));

    _currentUser = UserModel(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      name: role == UserRole.citizen ? 'Pratik Nidhalkar' : 'Sangram Recyclers',
      emailOrPhone: emailOrPhone,
      role: role,
      ecoPoints: 240,
      isGuest: false,
    );
    debugPrint('AuthService: Signed in as ${_currentUser?.name} (${role.name})');
    return _currentUser!;
  }

  /// Continue as guest
  Future<UserModel> continueAsGuest({UserRole role = UserRole.citizen}) async {
    _currentUser = UserModel.guest(role: role);
    return _currentUser!;
  }

  /// Sign out
  Future<void> signOut() async {
    _currentUser = null;
  }
}

