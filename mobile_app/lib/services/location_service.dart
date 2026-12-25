import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/location_model.dart';
import 'auth_service.dart';

class LocationApiException implements Exception {
  final String message;
  final int? statusCode;

  const LocationApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real HTTP service for user-owned Saved Locations backed by /api/v1/locations.
class LocationService {
  LocationService._();

  static final LocationService instance = LocationService._();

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

  Uri _uri([String path = '']) => AppConstants.apiV1Uri('/locations$path');

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const LocationApiException(
        'Sign in to manage saved locations.',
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

  Future<List<SavedLocationModel>> fetchSavedLocations() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri(), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => SavedLocationModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw LocationApiException(
        _extractError(resp, 'Failed to load saved locations.'),
        statusCode: resp.statusCode,
      );
    } on LocationApiException {
      rethrow;
    } on TimeoutException {
      throw const LocationApiException('Timed out while loading saved locations.');
    } catch (_) {
      throw LocationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<SavedLocationModel> createSavedLocation({
    required String label,
    required double latitude,
    required double longitude,
    String? addressLine,
    String? area,
    String? city,
    bool isDefault = false,
  }) async {
    final payload = <String, dynamic>{
      'label': label.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'is_default': isDefault,
      if (addressLine != null && addressLine.trim().isNotEmpty)
        'address_line': addressLine.trim(),
      if (area != null && area.trim().isNotEmpty) 'area': area.trim(),
      if (city != null && city.trim().isNotEmpty) 'city': city.trim(),
    };

    try {
      final resp = await _authedRequest(
        (h) => _client.post(_uri(), headers: h, body: jsonEncode(payload)),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return SavedLocationModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw LocationApiException(
        _extractError(resp, 'Failed to save location.'),
        statusCode: resp.statusCode,
      );
    } on LocationApiException {
      rethrow;
    } on TimeoutException {
      throw const LocationApiException('Timed out while saving location.');
    } catch (_) {
      throw LocationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<SavedLocationModel> updateSavedLocation({
    required String locationId,
    String? label,
    double? latitude,
    double? longitude,
    String? addressLine,
    String? area,
    String? city,
    bool? isDefault,
  }) async {
    final payload = <String, dynamic>{};
    if (label != null) payload['label'] = label.trim();
    if (latitude != null) payload['latitude'] = latitude;
    if (longitude != null) payload['longitude'] = longitude;
    if (addressLine != null) payload['address_line'] = addressLine.trim();
    if (area != null) payload['area'] = area.trim();
    if (city != null) payload['city'] = city.trim();
    if (isDefault != null) payload['is_default'] = isDefault;

    try {
      final resp = await _authedRequest(
        (h) => _client.patch(
          _uri('/$locationId'),
          headers: h,
          body: jsonEncode(payload),
        ),
      );
      if (resp.statusCode == 200) {
        return SavedLocationModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw LocationApiException(
        _extractError(resp, 'Failed to update saved location.'),
        statusCode: resp.statusCode,
      );
    } on LocationApiException {
      rethrow;
    } on TimeoutException {
      throw const LocationApiException('Timed out while updating location.');
    } catch (_) {
      throw LocationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<void> deleteSavedLocation(String locationId) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.delete(_uri('/$locationId'), headers: h),
      );
      if (resp.statusCode == 204 || resp.statusCode == 200) {
        return;
      }
      throw LocationApiException(
        _extractError(resp, 'Failed to delete saved location.'),
        statusCode: resp.statusCode,
      );
    } on LocationApiException {
      rethrow;
    } on TimeoutException {
      throw const LocationApiException('Timed out while deleting location.');
    } catch (_) {
      throw LocationApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<SavedLocationModel> setDefaultSavedLocation(String locationId) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(_uri('/$locationId/default'), headers: h),
      );
      if (resp.statusCode == 200) {
        return SavedLocationModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw LocationApiException(
        _extractError(resp, 'Failed to set default location.'),
        statusCode: resp.statusCode,
      );
    } on LocationApiException {
      rethrow;
    } on TimeoutException {
      throw const LocationApiException('Timed out updating default location.');
    } catch (_) {
      throw LocationApiException('Could not reach server at $baseUrl.');
    }
  }
}
