import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/route_trip_models.dart';
import 'auth_service.dart';

class RouteTripApiException implements Exception {
  final String message;
  final int? statusCode;

  const RouteTripApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real HTTP client for Collector Routes, Route Optimization, and Active Trip GPS Tracking.
class RouteTripService {
  RouteTripService._();

  static final RouteTripService instance = RouteTripService._();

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

  Uri _routesUri([String path = '']) => AppConstants.apiV1Uri('/routes$path');
  Uri _tripsUri([String path = '']) => AppConstants.apiV1Uri('/trips$path');

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const RouteTripApiException(
        'Sign in to manage routes and active trips.',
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

  Future<List<EligiblePickupModel>> fetchEligiblePickups() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_routesUri('/eligible-pickups'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => EligiblePickupModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to load eligible pickups.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out loading assigned pickups.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<List<CollectorRouteModel>> fetchRoutes() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_routesUri(), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => CollectorRouteModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to load collector routes.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out loading routes.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<CollectorRouteModel> createRoute({
    String title = 'Daily Collection Route',
    List<String> pickupIds = const [],
    double? originLatitude,
    double? originLongitude,
    bool optimizeImmediately = false,
  }) async {
    final payload = <String, dynamic>{
      'title': title.trim().isEmpty ? 'Daily Collection Route' : title.trim(),
      'pickup_ids': pickupIds,
      'optimize_immediately': optimizeImmediately,
      if (originLatitude != null && originLongitude != null)
        'origin_latitude': originLatitude,
      if (originLatitude != null && originLongitude != null)
        'origin_longitude': originLongitude,
    };
    try {
      final resp = await _authedRequest(
        (h) => _client.post(_routesUri(), headers: h, body: jsonEncode(payload)),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return CollectorRouteModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to create route.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out creating route.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<CollectorRouteModel> addStops(
    String routeId,
    List<String> pickupIds,
  ) async {
    return _postRouteAction(
      '/$routeId/stops',
      body: {'pickup_ids': pickupIds},
      fallback: 'Failed to add route stops.',
    );
  }

  Future<CollectorRouteModel> reorderStops(
    String routeId,
    List<String> stopIds,
  ) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.patch(
          _routesUri('/$routeId/reorder'),
          headers: h,
          body: jsonEncode({'stop_ids': stopIds}),
        ),
      );
      if (resp.statusCode == 200) {
        return CollectorRouteModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to reorder stops.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out reordering stops.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<CollectorRouteModel> optimizeRoute(
    String routeId, {
    double? originLatitude,
    double? originLongitude,
  }) async {
    final body = <String, dynamic>{};
    if (originLatitude != null && originLongitude != null) {
      body['origin_latitude'] = originLatitude;
      body['origin_longitude'] = originLongitude;
    }
    return _postRouteAction(
      '/$routeId/optimize',
      body: body.isEmpty ? null : body,
      fallback: 'Failed to optimize route.',
    );
  }

  Future<CollectorRouteModel> recalculateRoute(String routeId) async {
    return _postRouteAction(
      '/$routeId/recalculate',
      fallback: 'Failed to recalculate route distances.',
    );
  }

  Future<CollectorRouteModel> arriveAtStop(
    String routeId,
    String stopId, {
    String? notes,
  }) async {
    return _postRouteAction(
      '/$routeId/stops/$stopId/arrive',
      body: notes != null && notes.isNotEmpty ? {'notes': notes} : null,
      fallback: 'Failed to mark arrival.',
    );
  }

  Future<CollectorRouteModel> completeStop(
    String routeId,
    String stopId, {
    String? notes,
  }) async {
    return _postRouteAction(
      '/$routeId/stops/$stopId/complete',
      body: notes != null && notes.isNotEmpty ? {'notes': notes} : null,
      fallback: 'Failed to complete stop.',
    );
  }

  Future<CollectorRouteModel> skipStop(
    String routeId,
    String stopId, {
    String? notes,
  }) async {
    return _postRouteAction(
      '/$routeId/stops/$stopId/skip',
      body: notes != null && notes.isNotEmpty ? {'notes': notes} : null,
      fallback: 'Failed to skip stop.',
    );
  }

  Future<CollectorRouteModel> completeRoute(String routeId) => _postRouteAction(
        '/$routeId/complete',
        fallback: 'Failed to complete route.',
      );

  Future<CollectorRouteModel> cancelRoute(String routeId) => _postRouteAction(
        '/$routeId/cancel',
        fallback: 'Failed to cancel route.',
      );

  Future<CollectorRouteModel> _postRouteAction(
    String path, {
    Map<String, dynamic>? body,
    required String fallback,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _routesUri(path),
          headers: h,
          body: body != null ? jsonEncode(body) : null,
        ),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        return CollectorRouteModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, fallback),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Request timed out.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  // ------------------------- Active Trip Endpoints -------------------------

  Future<CurrentTripResponseModel> fetchCurrentTrip() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_tripsUri('/current'), headers: h),
      );
      if (resp.statusCode == 200) {
        return CurrentTripResponseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to fetch current trip.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out loading current trip.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<CurrentTripResponseModel> startTrip({String? routeId}) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _tripsUri('/start'),
          headers: h,
          body: jsonEncode({if (routeId != null) 'route_id': routeId}),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return CurrentTripResponseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to start active trip.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out starting trip.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<TripModel> pauseTrip(String tripId) =>
      _postTripTransition(tripId, 'pause', 'Failed to pause trip.');

  Future<TripModel> resumeTrip(String tripId) =>
      _postTripTransition(tripId, 'resume', 'Failed to resume trip.');

  Future<TripModel> stopTrip(String tripId) =>
      _postTripTransition(tripId, 'stop', 'Failed to stop trip.');

  Future<TripModel> completeTrip(String tripId) =>
      _postTripTransition(tripId, 'complete', 'Failed to complete trip.');

  Future<TripModel> _postTripTransition(
    String tripId,
    String action,
    String fallback,
  ) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(_tripsUri('/$tripId/$action'), headers: h),
      );
      if (resp.statusCode == 200) {
        return TripModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
      }
      throw RouteTripApiException(
        _extractError(resp, fallback),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Request timed out.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<TripModel> sendGpsPing({
    required String tripId,
    required double latitude,
    required double longitude,
    double accuracyM = 15.0,
    DateTime? recordedAt,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _tripsUri('/$tripId/ping'),
          headers: h,
          body: jsonEncode({
            'latitude': latitude,
            'longitude': longitude,
            'accuracy_m': accuracyM,
            if (recordedAt != null)
              'recorded_at': recordedAt.toUtc().toIso8601String(),
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return TripModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to record GPS ping.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out sending GPS update.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<HouseholdPickupTrackingModel> fetchHouseholdPickupTracking(
    String pickupId,
  ) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_tripsUri('/pickups/$pickupId/status'), headers: h),
      );
      if (resp.statusCode == 200) {
        return HouseholdPickupTrackingModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to load pickup trip status.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out loading pickup tracking.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<AdminTripsOverviewModel> fetchAdminTripsOverview() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_tripsUri('/admin/overview'), headers: h),
      );
      if (resp.statusCode == 200) {
        return AdminTripsOverviewModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw RouteTripApiException(
        _extractError(resp, 'Failed to load active trips overview.'),
        statusCode: resp.statusCode,
      );
    } on RouteTripApiException {
      rethrow;
    } on TimeoutException {
      throw const RouteTripApiException('Timed out loading admin trip overview.');
    } catch (_) {
      throw RouteTripApiException('Could not reach server at $baseUrl.');
    }
  }
}
