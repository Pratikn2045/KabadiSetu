import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/listing_model.dart';
import 'auth_service.dart';

class ListingException implements Exception {
  final String message;
  final int? statusCode;

  const ListingException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real HTTP service for household waste listings backed by FastAPI + SQL DB.
class ListingService {
  ListingService._();

  static final ListingService instance = ListingService._();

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

  Uri _uri([String path = '']) => AppConstants.apiV1Uri('/listings$path');

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const ListingException(
        'Please sign in with your KabadiSetu account to manage waste listings.',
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

  Future<http.Response> _withTokenRefresh(
    Future<http.Response> Function(Map<String, String> headers) requestFn,
  ) async {
    var response = await requestFn(_authHeaders()).timeout(AppConstants.apiTimeout);
    if (response.statusCode == 401 &&
        await AuthService.instance.refreshSession()) {
      response = await requestFn(_authHeaders()).timeout(AppConstants.apiTimeout);
    }
    return response;
  }

  /// Fetches listings scoped to the signed-in user's server-side role.
  Future<List<WasteListingModel>> fetchListings({
    String? status,
    String? category,
    bool mineOnly = false,
    String? sortBy,
    double? maxDistanceKm,
    double? originLat,
    double? originLng,
  }) async {
    final query = <String, String>{};
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (category != null && category.isNotEmpty) query['category'] = category;
    if (mineOnly) query['mine'] = 'true';
    if (sortBy != null && sortBy.isNotEmpty) query['sort_by'] = sortBy;
    if (maxDistanceKm != null) {
      query['max_distance_km'] = maxDistanceKm.toString();
    }
    if (originLat != null && originLng != null) {
      query['origin_lat'] = originLat.toString();
      query['origin_lng'] = originLng.toString();
    }

    final uri = _uri().replace(queryParameters: query.isEmpty ? null : query);
    try {
      final response = await _withTokenRefresh(
        (headers) => _client.get(uri, headers: headers),
      );
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as List<dynamic>;
        return decoded
            .map((e) => WasteListingModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ListingException(
        _extractError(response, 'Failed to load listings (HTTP ${response.statusCode}).'),
        statusCode: response.statusCode,
      );
    } on ListingException {
      rethrow;
    } on TimeoutException {
      throw const ListingException('Timed out while loading waste listings.');
    } catch (_) {
      throw ListingException(
        'Could not reach server at $baseUrl.',
      );
    }
  }

  /// Fetches a single waste listing by ID via GET /api/v1/listings/{id}.
  Future<WasteListingModel> fetchListingById(String listingId) async {
    try {
      final response = await _withTokenRefresh(
        (headers) => _client.get(_uri('/$listingId'), headers: headers),
      );
      if (response.statusCode == 200) {
        return WasteListingModel.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ListingException(
        _extractError(response, 'Failed to load listing details (HTTP ${response.statusCode}).'),
        statusCode: response.statusCode,
      );
    } on ListingException {
      rethrow;
    } on TimeoutException {
      throw const ListingException('Timed out while loading listing details.');
    } catch (_) {
      throw ListingException('Could not reach server at $baseUrl.');
    }
  }

  /// Creates a new waste listing via POST /api/v1/listings.
  Future<WasteListingModel> createListing({
    required String title,
    required String category,
    required double estimatedWeightKg,
    String condition = 'clean',
    String? description,
    String? city,
    String? area,
    String? addressLine,
    String? savedLocationId,
    double? latitude,
    double? longitude,
    String? preferredTimeSlot,
    String status = 'open',
    String? aiScanId,
  }) async {
    final payload = <String, dynamic>{
      'title': title.trim(),
      'category': category.trim(),
      'estimated_weight_kg': estimatedWeightKg,
      'condition': condition,
      'status': status,
    };
    if (description != null && description.trim().isNotEmpty) {
      payload['description'] = description.trim();
    }
    if (city != null && city.trim().isNotEmpty) payload['city'] = city.trim();
    if (area != null && area.trim().isNotEmpty) payload['area'] = area.trim();
    if (addressLine != null && addressLine.trim().isNotEmpty) {
      payload['address_line'] = addressLine.trim();
    }
    if (savedLocationId != null && savedLocationId.trim().isNotEmpty) {
      payload['saved_location_id'] = savedLocationId.trim();
    }
    if (latitude != null && longitude != null) {
      payload['latitude'] = latitude;
      payload['longitude'] = longitude;
    }
    if (preferredTimeSlot != null && preferredTimeSlot.trim().isNotEmpty) {
      payload['preferred_time_slot'] = preferredTimeSlot.trim();
    }
    if (aiScanId != null && aiScanId.trim().isNotEmpty) {
      payload['ai_scan_id'] = aiScanId.trim();
    }

    try {
      final response = await _withTokenRefresh(
        (headers) => _client.post(
          _uri(),
          headers: headers,
          body: jsonEncode(payload),
        ),
      );
      if (response.statusCode == 201 || response.statusCode == 200) {
        return WasteListingModel.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ListingException(
        _extractError(response, 'Failed to create listing (HTTP ${response.statusCode}).'),
        statusCode: response.statusCode,
      );
    } on ListingException {
      rethrow;
    } on TimeoutException {
      throw const ListingException('Timed out while creating listing.');
    } catch (_) {
      throw ListingException(
        'Could not reach server at $baseUrl.',
      );
    }
  }

  /// Updates an existing draft/open listing via PATCH /api/v1/listings/{id}.
  Future<WasteListingModel> updateListing({
    required String listingId,
    String? title,
    String? category,
    double? estimatedWeightKg,
    String? condition,
    String? description,
    String? city,
    String? area,
    String? addressLine,
    String? savedLocationId,
    double? latitude,
    double? longitude,
    String? preferredTimeSlot,
    String? status,
  }) async {
    final payload = <String, dynamic>{};
    if (title != null && title.trim().isNotEmpty) payload['title'] = title.trim();
    if (category != null && category.trim().isNotEmpty) {
      payload['category'] = category.trim();
    }
    if (estimatedWeightKg != null) {
      payload['estimated_weight_kg'] = estimatedWeightKg;
    }
    if (condition != null) payload['condition'] = condition;
    if (description != null) payload['description'] = description.trim();
    if (city != null) payload['city'] = city.trim();
    if (area != null) payload['area'] = area.trim();
    if (addressLine != null) payload['address_line'] = addressLine.trim();
    if (savedLocationId != null && savedLocationId.trim().isNotEmpty) {
      payload['saved_location_id'] = savedLocationId.trim();
    }
    if (latitude != null && longitude != null) {
      payload['latitude'] = latitude;
      payload['longitude'] = longitude;
    }
    if (preferredTimeSlot != null) {
      payload['preferred_time_slot'] = preferredTimeSlot.trim();
    }
    if (status != null) payload['status'] = status;

    try {
      final response = await _withTokenRefresh(
        (headers) => _client.patch(
          _uri('/$listingId'),
          headers: headers,
          body: jsonEncode(payload),
        ),
      );
      if (response.statusCode == 200) {
        return WasteListingModel.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ListingException(
        _extractError(response, 'Failed to update listing (HTTP ${response.statusCode}).'),
        statusCode: response.statusCode,
      );
    } on ListingException {
      rethrow;
    } on TimeoutException {
      throw const ListingException('Timed out while updating listing.');
    } catch (_) {
      throw ListingException(
        'Could not reach server at $baseUrl.',
      );
    }
  }

  /// Cancels an open/draft listing via DELETE /api/v1/listings/{id}.
  Future<WasteListingModel> cancelListing(String listingId) async {
    try {
      final response = await _withTokenRefresh(
        (headers) => _client.delete(_uri('/$listingId'), headers: headers),
      );
      if (response.statusCode == 200) {
        return WasteListingModel.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ListingException(
        _extractError(response, 'Failed to cancel listing (HTTP ${response.statusCode}).'),
        statusCode: response.statusCode,
      );
    } on ListingException {
      rethrow;
    } on TimeoutException {
      throw const ListingException('Timed out while cancelling listing.');
    } catch (_) {
      throw ListingException(
        'Could not reach server at $baseUrl.',
      );
    }
  }

  /// Uploads and attaches a waste photo via POST /api/v1/listings/{id}/image.
  Future<WasteListingModel> uploadListingImage({
    required String listingId,
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    Future<http.Response> sendMultipart(String token) async {
      final req = http.MultipartRequest('POST', _uri('/$listingId/image'))
        ..headers['Authorization'] = 'Bearer $token'
        ..files.add(
          http.MultipartFile.fromBytes(
            'file',
            imageBytes,
            filename: fileName.isNotEmpty ? fileName : 'scrap.jpg',
          ),
        );
      final streamed = await _client.send(req).timeout(AppConstants.apiTimeout);
      return http.Response.fromStream(streamed);
    }

    final initialToken = AuthService.instance.accessToken;
    if (initialToken == null || initialToken.isEmpty) {
      throw const ListingException(
        'Please sign in with your KabadiSetu account to upload listing images.',
        statusCode: 401,
      );
    }

    try {
      var response = await sendMultipart(initialToken);
      if (response.statusCode == 401 &&
          await AuthService.instance.refreshSession()) {
        final refreshed = AuthService.instance.accessToken;
        if (refreshed != null && refreshed.isNotEmpty) {
          response = await sendMultipart(refreshed);
        }
      }
      if (response.statusCode == 200) {
        return WasteListingModel.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ListingException(
        _extractError(
          response,
          'Failed to upload listing photo (HTTP ${response.statusCode}).',
        ),
        statusCode: response.statusCode,
      );
    } on ListingException {
      rethrow;
    } on TimeoutException {
      throw const ListingException('Timed out uploading listing photo.');
    } catch (_) {
      throw ListingException('Could not reach server at $baseUrl.');
    }
  }
}
