import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../core/utils/local_storage.dart';
import '../models/user_model.dart';

/// Exception thrown by [AuthService] containing user-facing server/network details.
class AuthException implements Exception {
  final String message;
  final int? statusCode;

  const AuthException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real FastAPI JWT authentication, registration, refresh, and profile service.
class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  http.Client _client = http.Client();
  UserModel? _currentUser;
  String? _accessToken;
  String? _refreshToken;

  UserModel? get currentUser => _currentUser;
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  bool get isAuthenticated => _currentUser?.isAuthenticated ?? false;
  bool get isGuest => _currentUser?.isGuest ?? false;

  @visibleForTesting
  void setHttpClientForTest(http.Client client) {
    _client = client;
  }

  @visibleForTesting
  void resetHttpClientForTest() {
    _client = http.Client();
  }

  String get baseUrl => AppConstants.effectiveApiBaseUrl;

  Uri _uri(String path) => AppConstants.apiV1Uri('/auth$path');

  String _extractErrorMessage(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String && detail.isNotEmpty) {
          return detail;
        }
        if (detail is Map<String, dynamic> && detail['message'] != null) {
          return detail['message'].toString();
        }
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map<String, dynamic> && first['msg'] != null) {
            return first['msg'].toString();
          }
        }
      }
    } catch (_) {}
    return fallback;
  }

  Future<UserModel> _persistAuthResponse(http.Response response) async {
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final accessToken = data['access_token'] as String?;
    final refreshToken = data['refresh_token'] as String?;
    final userMap = data['user'] as Map<String, dynamic>?;

    if (accessToken == null || refreshToken == null || userMap == null) {
      throw const AuthException('Unexpected authentication response from server.');
    }

    final user = UserModel.fromBackendJson(userMap);
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _currentUser = user;

    await LocalStorage.saveAuthSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      userJson: jsonEncode(user.toJson()),
    );
    return user;
  }

  /// Registers a new user account via POST /api/v1/auth/register.
  Future<UserModel> register({
    required String fullName,
    String? email,
    String? phone,
    required String password,
    UserRole role = UserRole.household,
    String? city,
    String? area,
  }) async {
    final payload = <String, dynamic>{
      'full_name': fullName.trim(),
      'password': password,
      'role': role.apiValue,
    };
    if (email != null && email.trim().isNotEmpty) {
      payload['email'] = email.trim();
    }
    if (phone != null && phone.trim().isNotEmpty) {
      payload['phone'] = phone.trim();
    }
    if (city != null && city.trim().isNotEmpty) {
      payload['city'] = city.trim();
    }
    if (area != null && area.trim().isNotEmpty) {
      payload['area'] = area.trim();
    }

    try {
      final response = await _client
          .post(
            _uri('/register'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(AppConstants.apiTimeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        return await _persistAuthResponse(response);
      }
      throw AuthException(
        _extractErrorMessage(
          response,
          'Registration failed (HTTP ${response.statusCode}).',
        ),
        statusCode: response.statusCode,
      );
    } on AuthException {
      rethrow;
    } on TimeoutException {
      throw const AuthException(
        'Server timed out while registering. Verify the backend is running.',
      );
    } catch (e) {
      throw AuthException(
        'Unable to connect to authentication server ($baseUrl).',
      );
    }
  }

  /// Signs in via POST /api/v1/auth/login using email or phone + password.
  Future<UserModel> signIn({
    required String emailOrPhone,
    required String password,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/login'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'identifier': emailOrPhone.trim(),
              'password': password,
            }),
          )
          .timeout(AppConstants.apiTimeout);

      if (response.statusCode == 200) {
        return await _persistAuthResponse(response);
      }
      throw AuthException(
        _extractErrorMessage(
          response,
          'Sign in failed (HTTP ${response.statusCode}).',
        ),
        statusCode: response.statusCode,
      );
    } on AuthException {
      rethrow;
    } on TimeoutException {
      throw const AuthException(
        'Server timed out during sign in. Verify the backend is running.',
      );
    } catch (_) {
      throw AuthException(
        'Unable to reach authentication server at $baseUrl.',
      );
    }
  }

  /// Rotates refresh token via POST /api/v1/auth/refresh.
  Future<bool> refreshSession() async {
    final token = _refreshToken ?? await LocalStorage.getRefreshToken();
    if (token == null || token.isEmpty) {
      return false;
    }

    try {
      final response = await _client
          .post(
            _uri('/refresh'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': token}),
          )
          .timeout(AppConstants.apiTimeout);

      if (response.statusCode == 200) {
        await _persistAuthResponse(response);
        return true;
      }
    } catch (e) {
      debugPrint('AuthService.refreshSession error: $e');
    }

    await signOut(notifyServer: false);
    return false;
  }

  /// Attempts to restore a persisted session from LocalStorage and verify with /me.
  Future<UserModel?> restoreSession() async {
    final storedAccess = await LocalStorage.getAccessToken();
    final storedRefresh = await LocalStorage.getRefreshToken();
    final storedUserJson = await LocalStorage.getCachedUserJson();

    if (storedAccess == null || storedAccess.isEmpty) {
      return null;
    }

    _accessToken = storedAccess;
    _refreshToken = storedRefresh;

    if (storedUserJson != null) {
      try {
        _currentUser = UserModel.fromBackendJson(
          jsonDecode(storedUserJson) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    try {
      final meResp = await _client
          .get(_uri('/me'), headers: {'Authorization': 'Bearer $_accessToken'})
          .timeout(AppConstants.apiTimeout);

      if (meResp.statusCode == 200) {
        final user = UserModel.fromBackendJson(
          jsonDecode(meResp.body) as Map<String, dynamic>,
        );
        _currentUser = user;
        await LocalStorage.saveAuthSession(
          accessToken: _accessToken!,
          refreshToken: _refreshToken ?? '',
          userJson: jsonEncode(user.toJson()),
        );
        return user;
      }

      if (meResp.statusCode == 401) {
        final refreshed = await refreshSession();
        return refreshed ? _currentUser : null;
      }
    } catch (e) {
      debugPrint('AuthService.restoreSession offline fallback: $e');
    }

    return _currentUser;
  }

  /// Updates the current authenticated user's profile via PATCH /api/v1/auth/me.
  Future<UserModel> updateProfile({
    String? fullName,
    String? phone,
    String? city,
    String? area,
  }) async {
    if (!isAuthenticated || _accessToken == null) {
      throw const AuthException('Sign in to update your profile.');
    }

    final payload = <String, dynamic>{};
    if (fullName != null) payload['full_name'] = fullName.trim();
    if (phone != null) payload['phone'] = phone.trim();
    if (city != null) payload['city'] = city.trim();
    if (area != null) payload['area'] = area.trim();

    Future<http.Response> sendPatch() {
      return _client
          .patch(
            _uri('/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode(payload),
          )
          .timeout(AppConstants.apiTimeout);
    }

    try {
      var response = await sendPatch();
      if (response.statusCode == 401 && await refreshSession()) {
        response = await sendPatch();
      }

      if (response.statusCode == 200) {
        final updated = UserModel.fromBackendJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
        _currentUser = updated;
        await LocalStorage.saveAuthSession(
          accessToken: _accessToken!,
          refreshToken: _refreshToken ?? '',
          userJson: jsonEncode(updated.toJson()),
        );
        return updated;
      }

      throw AuthException(
        _extractErrorMessage(
          response,
          'Profile update failed (HTTP ${response.statusCode}).',
        ),
        statusCode: response.statusCode,
      );
    } on AuthException {
      rethrow;
    } on TimeoutException {
      throw const AuthException('Request timed out while updating profile.');
    } catch (_) {
      throw AuthException('Unable to reach server at $baseUrl to update profile.');
    }
  }

  /// Continues in an unauthenticated local guest preview session.
  Future<UserModel> continueAsGuest({UserRole role = UserRole.household}) async {
    _accessToken = null;
    _refreshToken = null;
    _currentUser = UserModel.guest(role: role);
    await LocalStorage.clearAuthSession();
    return _currentUser!;
  }

  /// Signs out, optionally revoking the refresh token on the backend.
  Future<void> signOut({bool notifyServer = true}) async {
    final tokenToRevoke = _refreshToken;
    if (notifyServer && tokenToRevoke != null && tokenToRevoke.isNotEmpty) {
      try {
        await _client
            .post(
              _uri('/logout'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'refresh_token': tokenToRevoke}),
            )
            .timeout(AppConstants.apiTimeout);
      } catch (e) {
        debugPrint('AuthService.signOut server notify ignored: $e');
      }
    }

    _currentUser = null;
    _accessToken = null;
    _refreshToken = null;
    await LocalStorage.clearAuthSession();
  }
}
