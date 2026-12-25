import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/ecosystem_models.dart';
import '../models/listing_model.dart';
import '../models/user_model.dart';
import 'auth_service.dart';

class EcosystemException implements Exception {
  final String message;
  final int? statusCode;

  const EcosystemException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real HTTP client covering Pickups, Transactions, Recyclers, ScrapDNA, and Analytics.
class EcosystemService {
  EcosystemService._();

  static final EcosystemService instance = EcosystemService._();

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

  Uri _uri(String path) => AppConstants.apiV1Uri(path);

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const EcosystemException(
        'Sign in to perform this action.',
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

  Future<List<PickupRequestModel>> fetchPickups() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/pickups'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => PickupRequestModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load pickups.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out while loading pickups.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<PickupRequestModel> requestPickup({
    required String listingId,
    String? scheduledWindow,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/pickups'),
          headers: h,
          body: jsonEncode({
            'listing_id': listingId,
            if (scheduledWindow != null && scheduledWindow.isNotEmpty)
              'scheduled_window': scheduledWindow,
            if (notes != null && notes.isNotEmpty) 'pickup_notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return PickupRequestModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to schedule pickup.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out while scheduling pickup.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<PickupRequestModel> acceptPickup(String pickupId) =>
      _postPickupTransition(pickupId, 'accept');

  Future<PickupRequestModel> rejectPickup(String pickupId, {String? reason}) =>
      _postPickupTransition(
        pickupId,
        'reject',
        body: reason != null && reason.isNotEmpty ? {'reason': reason} : null,
      );

  Future<PickupRequestModel> schedulePickup(
    String pickupId, {
    required String scheduledFor,
  }) =>
      _postPickupTransition(
        pickupId,
        'schedule',
        body: {'scheduled_for': scheduledFor},
      );

  Future<PickupRequestModel> startPickup(String pickupId) =>
      _postPickupTransition(pickupId, 'start');

  Future<PickupRequestModel> confirmPickupHandover(
    String pickupId, {
    String? notes,
  }) =>
      _postPickupTransition(
        pickupId,
        'confirm-handover',
        body: notes != null && notes.isNotEmpty ? {'notes': notes} : null,
      );

  Future<PickupRequestModel> cancelPickup(String pickupId) =>
      _postPickupTransition(pickupId, 'cancel');

  Future<PickupRequestModel> _postPickupTransition(
    String pickupId,
    String action, {
    Map<String, dynamic>? body,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/pickups/$pickupId/$action'),
          headers: h,
          body: body != null ? jsonEncode(body) : null,
        ),
      );
      if (resp.statusCode == 200) {
        return PickupRequestModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Pickup $action failed.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating pickup status.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<PickupRequestModel> completePickup({
    required String pickupId,
    required double actualWeightKg,
    required double ratePerKg,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/pickups/$pickupId/complete'),
          headers: h,
          body: jsonEncode({
            'actual_weight_kg': actualWeightKg,
            'rate_per_kg': ratePerKg,
            if (notes != null && notes.isNotEmpty) 'collector_notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return PickupRequestModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to complete pickup.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out completing pickup.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<TransactionModel>> fetchTransactions() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/pickups/transactions'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => TransactionModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load transactions.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading transactions.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<RecyclerProfileModel>> fetchRecyclers({
    bool verifiedOnly = false,
    String? sortBy,
    double? maxDistanceKm,
    double? originLat,
    double? originLng,
  }) async {
    final query = <String, String>{};
    if (verifiedOnly) query['verified_only'] = 'true';
    if (sortBy != null && sortBy.isNotEmpty) query['sort_by'] = sortBy;
    if (maxDistanceKm != null) {
      query['max_distance_km'] = maxDistanceKm.toString();
    }
    if (originLat != null && originLng != null) {
      query['origin_lat'] = originLat.toString();
      query['origin_lng'] = originLng.toString();
    }
    final uri = _uri('/recyclers').replace(
      queryParameters: query.isEmpty ? null : query,
    );
    try {
      final resp = AuthService.instance.isAuthenticated
          ? await _authedRequest((h) => _client.get(uri, headers: h))
          : await _client.get(uri).timeout(AppConstants.apiTimeout);
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => RecyclerProfileModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to fetch recyclers.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading recyclers.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> issueScrapDna({
    required String materialCategory,
    required double weightKg,
    String? originCity,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/scrap-dna'),
          headers: h,
          body: jsonEncode({
            'material_category': materialCategory,
            'weight_kg': weightKg,
            if (originCity != null && originCity.isNotEmpty)
              'origin_city': originCity,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to create ScrapDNA passport.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out issuing ScrapDNA passport.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> lookupScrapDna(
    String code, {
    bool publicOnly = false,
  }) async {
    final cleaned = code.trim().toUpperCase().replaceFirst(
          'KABADISETU://SCRAPDNA/',
          '',
        );
    final path =
        publicOnly ? '/scrap-dna/public/$cleaned' : '/scrap-dna/$cleaned';
    try {
      final resp = await _client.get(_uri(path)).timeout(AppConstants.apiTimeout);
      if (resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'ScrapDNA passport not found.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out verifying ScrapDNA passport.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> transferScrapDnaCustody({
    required String passportCode,
    required String toCustodianId,
    String stage = 'transferred',
    String? location,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/scrap-dna/$passportCode/transfer'),
          headers: h,
          body: jsonEncode({
            'to_custodian_id': toCustodianId,
            'stage': stage,
            if (location != null && location.isNotEmpty) 'location': location,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to transfer ScrapDNA custody.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out transferring ScrapDNA custody.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> appendScrapDnaEvent({
    required String passportCode,
    required String stage,
    String? location,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/scrap-dna/$passportCode/events'),
          headers: h,
          body: jsonEncode({
            'stage': stage,
            if (location != null && location.isNotEmpty) 'location': location,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to update ScrapDNA custody stage.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating ScrapDNA stage.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<ScrapDnaPassportModel>> fetchMyScrapDnaPassports() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/scrap-dna'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => ScrapDnaPassportModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load ScrapDNA passports.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading ScrapDNA passports.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> issueScrapDnaFromSource({
    required String sourceType,
    required String sourceId,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/scrap-dna/from-source'),
          headers: h,
          body: jsonEncode({
            'source_type': sourceType,
            'source_id': sourceId,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to link ScrapDNA passport from source.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out linking ScrapDNA passport.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> updateScrapDnaProcessing({
    required String passportCode,
    required String processingStatus,
    String? measuredWeightKg,
    String claimLevel = 'declared_by_recycler',
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/scrap-dna/$passportCode/processing'),
          headers: h,
          body: jsonEncode({
            'processing_status': processingStatus,
            if (measuredWeightKg != null && measuredWeightKg.isNotEmpty)
              'measured_weight_kg': measuredWeightKg,
            'claim_level': claimLevel,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to update recycler processing status.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating processing status.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> adminAuditScrapDna({
    required String passportCode,
    required String verificationStatus,
    String? processingClaimLevel,
    required String notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/scrap-dna/$passportCode/admin-audit'),
          headers: h,
          body: jsonEncode({
            'verification_status': verificationStatus,
            if (processingClaimLevel != null)
              'processing_claim_level': processingClaimLevel,
            'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to audit ScrapDNA passport.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out auditing ScrapDNA passport.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<ScrapDnaPassportModel> uploadScrapDnaEvidence({
    required String passportCode,
    required String evidenceType,
    required String title,
    required List<int> bytes,
    required String filename,
    String? notes,
  }) async {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const EcosystemException('Sign in required to upload evidence.', statusCode: 401);
    }
    try {
      final req = http.MultipartRequest(
        'POST',
        _uri('/scrap-dna/$passportCode/evidence'),
      );
      req.headers['Authorization'] = 'Bearer $token';
      req.fields['evidence_type'] = evidenceType;
      req.fields['title'] = title;
      if (notes != null && notes.isNotEmpty) {
        req.fields['notes'] = notes;
      }
      req.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );
      final streamed = await _client.send(req).timeout(AppConstants.apiTimeout);
      final resp = await http.Response.fromStream(streamed);
      if (resp.statusCode == 200) {
        return ScrapDnaPassportModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to upload ScrapDNA evidence.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out uploading ScrapDNA evidence.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<AnalyticsSummaryModel> fetchAnalyticsSummary() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/analytics/summary'), headers: h),
      );
      if (resp.statusCode == 200) {
        return AnalyticsSummaryModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load analytics summary.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading analytics.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<PickupOfferModel>> fetchOffers({String? listingId}) async {
    final uri = _uri('/offers').replace(
      queryParameters: (listingId != null && listingId.isNotEmpty)
          ? {'listing_id': listingId}
          : null,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => PickupOfferModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load pickup offers.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading offers.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<PickupOfferModel> submitOffer({
    required String listingId,
    required double offeredRatePerKg,
    String? proposedPickupWindow,
    String? message,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/offers'),
          headers: h,
          body: jsonEncode({
            'listing_id': listingId,
            'offered_rate_per_kg': offeredRatePerKg,
            if (proposedPickupWindow != null && proposedPickupWindow.isNotEmpty)
              'proposed_pickup_window': proposedPickupWindow,
            if (message != null && message.isNotEmpty) 'message': message,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return PickupOfferModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to submit offer.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out submitting offer.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<PickupOfferModel> acceptOffer(String offerId) =>
      _postOfferAction(offerId, 'accept');

  Future<PickupOfferModel> rejectOffer(String offerId) =>
      _postOfferAction(offerId, 'reject');

  Future<PickupOfferModel> withdrawOffer(String offerId) =>
      _postOfferAction(offerId, 'withdraw');

  Future<PickupOfferModel> _postOfferAction(String offerId, String action) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(_uri('/offers/$offerId/$action'), headers: h),
      );
      if (resp.statusCode == 200) {
        return PickupOfferModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Offer $action failed.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating offer.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<RecyclerProfileModel?> fetchMyRecyclerProfile() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/recyclers/me'), headers: h),
      );
      if (resp.statusCode == 200) {
        return RecyclerProfileModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      if (resp.statusCode == 404) {
        return null;
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load facility profile.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading facility profile.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<RecyclerProfileModel> upsertMyRecyclerProfile({
    required String facilityName,
    String? city,
    String? area,
    String? addressLine,
    String? savedLocationId,
    double? latitude,
    double? longitude,
    required List<String> acceptedCategories,
    String? operatingHours,
    bool doorstepPickup = true,
    String? licenseNumber,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.put(
          _uri('/recyclers/me'),
          headers: h,
          body: jsonEncode({
            'facility_name': facilityName,
            if (city != null && city.isNotEmpty) 'city': city,
            if (area != null && area.isNotEmpty) 'area': area,
            if (addressLine != null && addressLine.isNotEmpty)
              'address_line': addressLine,
            if (savedLocationId != null && savedLocationId.isNotEmpty)
              'saved_location_id': savedLocationId,
            if (latitude != null && longitude != null) 'latitude': latitude,
            if (latitude != null && longitude != null) 'longitude': longitude,
            'accepted_categories': acceptedCategories,
            if (operatingHours != null && operatingHours.isNotEmpty)
              'operating_hours': operatingHours,
            'doorstep_pickup': doorstepPickup,
            if (licenseNumber != null && licenseNumber.isNotEmpty)
              'license_number': licenseNumber,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return RecyclerProfileModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to save facility profile.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out saving facility profile.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<RecyclerProfileModel> uploadRecyclerEvidence({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final token = AuthService.instance.accessToken;
      if (token == null || token.isEmpty) {
        throw const EcosystemException('Sign in as a recycler first.', statusCode: 401);
      }
      final req = http.MultipartRequest('POST', _uri('/recyclers/me/evidence'));
      req.headers['Authorization'] = 'Bearer $token';
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: fileName.isEmpty ? 'facility_license.jpg' : fileName,
        ),
      );
      final streamed = await _client.send(req).timeout(AppConstants.apiTimeout);
      final resp = await http.Response.fromStream(streamed);
      if (resp.statusCode == 200) {
        return RecyclerProfileModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to upload verification document.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out uploading verification evidence.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<RecyclerBatchModel>> fetchRecyclerBatches() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/recyclers/batches'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => RecyclerBatchModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load facility batches.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading facility batches.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<RecyclerBatchModel> createRecyclerBatch({
    required String materialCategory,
    required double intakeWeightKg,
    String? pickupId,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/recyclers/batches'),
          headers: h,
          body: jsonEncode({
            'material_category': materialCategory,
            'intake_weight_kg': intakeWeightKg,
            if (pickupId != null && pickupId.isNotEmpty) 'pickup_id': pickupId,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return RecyclerBatchModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to record batch intake.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out recording batch intake.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<RecyclerBatchModel> updateRecyclerBatchStage({
    required String batchId,
    required String stage,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.patch(
          _uri('/recyclers/batches/$batchId'),
          headers: h,
          body: jsonEncode({'processing_stage': stage}),
        ),
      );
      if (resp.statusCode == 200) {
        return RecyclerBatchModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to update batch stage.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating batch stage.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<MatchingResultModel> matchRecyclersForListing(String listingId) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/matching/listings/$listingId'), headers: h),
      );
      if (resp.statusCode == 200) {
        return MatchingResultModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to match verified recyclers.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out matching recyclers.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  // ---------------------------------------------------------------------------
  // Admin Governance, Verification, Moderation & Rate Management
  // ---------------------------------------------------------------------------

  Future<List<UserModel>> fetchAdminUsers({String? query}) async {
    final uri = _uri('/admin/users').replace(
      queryParameters: (query != null && query.trim().isNotEmpty)
          ? {'q': query.trim()}
          : null,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => UserModel.fromBackendJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load users.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading users.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<UserModel> updateAdminUserRole({
    required String userId,
    required UserRole role,
    String? reason,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.patch(
          _uri('/admin/users/$userId/role'),
          headers: h,
          body: jsonEncode({
            'role': role.apiValue,
            if (reason != null && reason.isNotEmpty) 'reason': reason,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return UserModel.fromBackendJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to update user role.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating user role.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<UserModel> updateAdminUserStatus({
    required String userId,
    required bool isActive,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.patch(
          _uri('/admin/users/$userId/status'),
          headers: h,
          body: jsonEncode({'is_active': isActive}),
        ),
      );
      if (resp.statusCode == 200) {
        return UserModel.fromBackendJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to update user status.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating user status.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<RecyclerProfileModel> verifyRecycler({
    required String recyclerId,
    required bool isVerified,
    String? verificationStatus,
    String? adminRemarks,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/recyclers/$recyclerId/verify'),
          headers: h,
          body: jsonEncode({
            'is_verified': isVerified,
            if (verificationStatus != null)
              'verification_status': verificationStatus,
            if (adminRemarks != null && adminRemarks.isNotEmpty)
              'admin_remarks': adminRemarks,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return RecyclerProfileModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to update recycler verification.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out updating recycler verification.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<AdminMaterialRateModel>> fetchAdminMaterialRates() async {
    try {
      final resp = await _client
          .get(_uri('/valuation/rates'))
          .timeout(AppConstants.apiTimeout);
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawList = (decoded['materials'] as List?) ?? const [];
        return rawList
            .whereType<Map<String, dynamic>>()
            .map(AdminMaterialRateModel.fromJson)
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load material rates.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading material rates.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<AdminMaterialRateModel> createAdminMaterial({
    required String id,
    required String name,
    required String categoryId,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/admin/materials'),
          headers: h,
          body: jsonEncode({
            'id': id.trim().toLowerCase(),
            'name': name.trim(),
            'category_id': categoryId.trim().toLowerCase(),
            'recyclable': true,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return AdminMaterialRateModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to create material.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out creating material.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<AdminMaterialRateModel> upsertAdminMarketRate({
    required String materialId,
    required double ratePerKg,
    required String pricingSource,
    String? city,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.put(
          _uri('/valuation/rates/$materialId'),
          headers: h,
          body: jsonEncode({
            'rate_per_kg': ratePerKg,
            'currency': 'INR',
            'pricing_source': pricingSource.trim(),
            if (city != null && city.trim().isNotEmpty) 'city': city.trim(),
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return AdminMaterialRateModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to publish market rate.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out publishing market rate.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<WasteListingModel>> fetchAdminListings({String? query}) async {
    final uri = _uri('/admin/listings').replace(
      queryParameters: (query != null && query.trim().isNotEmpty)
          ? {'q': query.trim()}
          : null,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => WasteListingModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load admin listings.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading admin listings.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<WasteListingModel> moderateAdminListing({
    required String listingId,
    required String status,
    String? reason,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _uri('/admin/listings/$listingId/moderate'),
          headers: h,
          body: jsonEncode({
            'status': status,
            if (reason != null && reason.isNotEmpty) 'reason': reason,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return WasteListingModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to moderate listing.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out moderating listing.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<TransactionModel>> fetchAdminTransactions() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_uri('/admin/transactions'), headers: h),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => TransactionModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load platform transactions.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading platform transactions.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }

  Future<List<AuditLogModel>> fetchAdminAuditLogs({
    int limit = 50,
    int offset = 0,
    String? action,
    String? q,
  }) async {
    try {
      final params = <String, String>{
        'limit': '$limit',
        'offset': '$offset',
        if (action != null && action.isNotEmpty) 'action': action,
        if (q != null && q.isNotEmpty) 'q': q,
      };
      final uri = _uri('/admin/audit-logs').replace(
        queryParameters: params,
      );
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => AuditLogModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load audit logs.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading audit logs.');
    } catch (_) {
      throw EcosystemException('Could not reach backend server at $baseUrl.');
    }
  }
}
