import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/notification_model.dart';
import 'auth_service.dart';

class NotificationApiException implements Exception {
  final String message;
  final int? statusCode;

  const NotificationApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Persistent Smart Notification Centre HTTP client backed by /api/v1/notifications.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  http.Client _client = http.Client();

  @visibleForTesting
  void setHttpClientForTest(http.Client client) {
    _client = client;
  }

  @visibleForTesting
  void resetHttpClientForTest() {
    _client = http.Client();
  }

  String get baseUrl => AppConstants.effectiveApiBaseUrl;

  Uri _uri([String path = '']) => AppConstants.apiV1Uri('/notifications$path');

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const NotificationApiException(
        'Sign in to view notifications.',
        statusCode: 401,
      );
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  String _extractError(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        return decoded['detail'].toString();
      }
    } catch (_) {}
    return fallback;
  }

  Future<http.Response> _authedRequest(
    Future<http.Response> Function(Map<String, String> headers) fn,
  ) async {
    var resp = await fn(_authHeaders()).timeout(AppConstants.apiTimeout);
    if (resp.statusCode == 401 && await AuthService.instance.refreshSession()) {
      resp = await fn(_authHeaders()).timeout(AppConstants.apiTimeout);
    }
    return resp;
  }

  Future<NotificationListResponseModel> fetchNotifications({
    bool unreadOnly = false,
    String? category,
    int limit = 20,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (unreadOnly) 'unread_only': 'true',
      if (category != null && category.trim().isNotEmpty)
        'category': category.trim().toLowerCase(),
    };
    final uri = _uri().replace(queryParameters: query);
    try {
      final resp = await _authedRequest(
        (h) => _client.get(uri, headers: h),
      );
      if (resp.statusCode == 200) {
        return NotificationListResponseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw NotificationApiException(
        _extractError(resp, 'Failed to load notifications.'),
        statusCode: resp.statusCode,
      );
    } on NotificationApiException {
      rethrow;
    } on TimeoutException {
      throw const NotificationApiException('Timed out loading notifications.');
    } catch (_) {
      throw NotificationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<int> fetchUnreadCount() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/unread-count'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        return (decoded['unread_count'] as num?)?.toInt() ?? 0;
      }
      throw NotificationApiException(
        _extractError(resp, 'Failed to load unread count.'),
        statusCode: resp.statusCode,
      );
    } on NotificationApiException {
      rethrow;
    } on TimeoutException {
      throw const NotificationApiException('Timed out loading unread count.');
    } catch (_) {
      throw NotificationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<UserNotificationModel> markAsRead(String notificationId) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.patch(_uri('/$notificationId/read'), headers: h),
      );
      if (resp.statusCode == 200) {
        return UserNotificationModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw NotificationApiException(
        _extractError(resp, 'Failed to mark notification as read.'),
        statusCode: resp.statusCode,
      );
    } on NotificationApiException {
      rethrow;
    } on TimeoutException {
      throw const NotificationApiException('Timed out updating notification.');
    } catch (_) {
      throw NotificationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<MarkAllReadResponseModel> markAllAsRead() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(_uri('/read-all'), headers: h),
      );
      if (resp.statusCode == 200) {
        return MarkAllReadResponseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw NotificationApiException(
        _extractError(resp, 'Failed to mark all notifications as read.'),
        statusCode: resp.statusCode,
      );
    } on NotificationApiException {
      rethrow;
    } on TimeoutException {
      throw const NotificationApiException('Timed out updating notifications.');
    } catch (_) {
      throw NotificationApiException('Could not reach server at $baseUrl.');
    }
  }
}
