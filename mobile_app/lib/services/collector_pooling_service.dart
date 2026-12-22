import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/collector_pooling_models.dart';
import 'auth_service.dart';
import 'ecosystem_service.dart';

/// HTTP client for Collective Scrap Pooling & Smart Matching endpoints (Phase 2).
class CollectorPoolingService {
  CollectorPoolingService._();

  static final CollectorPoolingService instance = CollectorPoolingService._();

  http.Client _client = http.Client();

  @visibleForTesting
  void setHttpClientForTest(http.Client client) {
    _client = client;
  }

  @visibleForTesting
  void resetHttpClientForTest() {
    _client = http.Client();
  }

  Uri _uri(String suffix, [Map<String, String>? query]) {
    final base = AppConstants.apiV1Uri('/collector/pooling$suffix');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: query);
  }

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const EcosystemException(
        'Sign in to access collective scrap pooling.',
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

  Future<http.Response> _authed(
    Future<http.Response> Function(Map<String, String> headers) fn,
  ) async {
    var resp = await fn(_authHeaders()).timeout(AppConstants.apiTimeout);
    if (resp.statusCode == 401 && await AuthService.instance.refreshSession()) {
      resp = await fn(_authHeaders()).timeout(AppConstants.apiTimeout);
    }
    return resp;
  }

  Future<List<CollectorGroupModel>> fetchGroups({
    bool mineOnly = false,
    String? city,
    String? material,
  }) async {
    final query = <String, String>{};
    if (mineOnly) query['mine_only'] = 'true';
    if (city != null && city.isNotEmpty) query['city'] = city;
    if (material != null && material.isNotEmpty) query['material'] = material;
    try {
      final resp = await _authed((h) => _client.get(_uri('/groups', query), headers: h));
      if (resp.statusCode == 200) {
        final list = jsonDecode(resp.body) as List<dynamic>;
        return list
            .map((e) => CollectorGroupModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Failed to load collector groups.'),
        statusCode: resp.statusCode,
      );
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading collector groups.');
    } catch (_) {
      throw EcosystemException(
        'Could not reach backend at ${AppConstants.effectiveApiBaseUrl}.',
      );
    }
  }

  Future<CollectorGroupModel> createGroup({
    required String name,
    String? description,
    String? city,
    String? area,
    String? primaryMaterial,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/groups'),
        headers: h,
        body: jsonEncode({
          'name': name,
          if (description != null && description.isNotEmpty)
            'description': description,
          if (city != null && city.isNotEmpty) 'city': city,
          if (area != null && area.isNotEmpty) 'area': area,
          if (primaryMaterial != null && primaryMaterial.isNotEmpty)
            'primary_material': primaryMaterial,
        }),
      ),
    );
    if (resp.statusCode == 201) {
      return CollectorGroupModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to create collector group.'),
      statusCode: resp.statusCode,
    );
  }

  Future<CollectorGroupModel> fetchGroupDetail(String groupId) async {
    final resp = await _authed(
      (h) => _client.get(_uri('/groups/$groupId'), headers: h),
    );
    if (resp.statusCode == 200) {
      return CollectorGroupModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to load collector group details.'),
      statusCode: resp.statusCode,
    );
  }

  Future<CollectorGroupModel> inviteGroupMember({
    required String groupId,
    required String emailOrPhone,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/groups/$groupId/invite'),
        headers: h,
        body: jsonEncode({'email_or_phone': emailOrPhone}),
      ),
    );
    if (resp.statusCode == 200) {
      return CollectorGroupModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to invite collector.'),
      statusCode: resp.statusCode,
    );
  }

  Future<CollectorGroupModel> acceptInvite(String groupId) async {
    final resp = await _authed(
      (h) => _client.post(_uri('/groups/$groupId/accept-invite'), headers: h),
    );
    if (resp.statusCode == 200) {
      return CollectorGroupModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to accept group invitation.'),
      statusCode: resp.statusCode,
    );
  }

  Future<CollectorGroupModel> joinGroup(String groupId) async {
    final resp = await _authed(
      (h) => _client.post(_uri('/groups/$groupId/join'), headers: h),
    );
    if (resp.statusCode == 200) {
      return CollectorGroupModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to join collector group.'),
      statusCode: resp.statusCode,
    );
  }

  Future<CollectorGroupModel> leaveGroup(String groupId) async {
    final resp = await _authed(
      (h) => _client.post(_uri('/groups/$groupId/leave'), headers: h),
    );
    if (resp.statusCode == 200) {
      return CollectorGroupModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to leave collector group.'),
      statusCode: resp.statusCode,
    );
  }

  Future<List<ScrapPoolModel>> fetchPools({
    String? groupId,
    String? statusFilter,
    String? material,
  }) async {
    final query = <String, String>{};
    if (groupId != null && groupId.isNotEmpty) query['group_id'] = groupId;
    if (statusFilter != null && statusFilter.isNotEmpty) {
      query['status'] = statusFilter;
    }
    if (material != null && material.isNotEmpty) query['material'] = material;
    final resp = await _authed((h) => _client.get(_uri('/pools', query), headers: h));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list
          .map((e) => ScrapPoolModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to load scrap pools.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> createPool({
    required String groupId,
    required String title,
    required String materialCategory,
    String? materialGrade,
    String acceptedQuality = 'any',
    String unit = 'kg',
    required double targetQuantity,
    required double minThresholdQuantity,
    String? city,
    String? area,
    String? notes,
    bool openImmediately = true,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools'),
        headers: h,
        body: jsonEncode({
          'group_id': groupId,
          'title': title,
          'material_category': materialCategory,
          if (materialGrade != null && materialGrade.isNotEmpty)
            'material_grade': materialGrade,
          'accepted_quality': acceptedQuality,
          'unit': unit,
          'target_quantity': targetQuantity,
          'min_threshold_quantity': minThresholdQuantity,
          if (city != null && city.isNotEmpty) 'city': city,
          if (area != null && area.isNotEmpty) 'area': area,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
          'open_immediately': openImmediately,
        }),
      ),
    );
    if (resp.statusCode == 201) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to create scrap pool.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> fetchPoolDetail(String poolId) async {
    final resp = await _authed(
      (h) => _client.get(_uri('/pools/$poolId'), headers: h),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to load pool details.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> openPool(String poolId) async {
    final resp = await _authed(
      (h) => _client.post(_uri('/pools/$poolId/open'), headers: h),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to open scrap pool.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> proposeContribution({
    required String poolId,
    String? inventoryItemId,
    required String materialCategory,
    String? materialGrade,
    required String quality,
    required double quantity,
    required String unit,
    required String sourceType,
    String? location,
    String? notes,
    required bool consentConfirmed,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools/$poolId/contributions'),
        headers: h,
        body: jsonEncode({
          if (inventoryItemId != null && inventoryItemId.isNotEmpty)
            'inventory_item_id': inventoryItemId,
          'material_category': materialCategory,
          if (materialGrade != null && materialGrade.isNotEmpty)
            'material_grade': materialGrade,
          'quality': quality,
          'quantity': quantity,
          'unit': unit,
          'source_type': sourceType,
          if (location != null && location.isNotEmpty) 'location': location,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
          'consent_confirmed': consentConfirmed,
        }),
      ),
    );
    if (resp.statusCode == 201) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to propose material contribution.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> acceptContribution(
    String poolId,
    String contributionId,
  ) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools/$poolId/contributions/$contributionId/accept'),
        headers: h,
      ),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to accept contribution.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> rejectContribution(
    String poolId,
    String contributionId, {
    String? reason,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools/$poolId/contributions/$contributionId/reject'),
        headers: h,
        body: jsonEncode({if (reason != null && reason.isNotEmpty) 'reason': reason}),
      ),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to reject contribution.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> withdrawContribution(
    String poolId,
    String contributionId,
  ) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools/$poolId/contributions/$contributionId/withdraw'),
        headers: h,
      ),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to withdraw contribution.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> markPoolReady(String poolId) async {
    final resp = await _authed(
      (h) => _client.post(_uri('/pools/$poolId/ready'), headers: h),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to mark pool ready.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> approvePoolCommit(String poolId) async {
    final resp = await _authed(
      (h) => _client.post(_uri('/pools/$poolId/approve-commit'), headers: h),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to approve commit.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> completePool(
    String poolId, {
    String? reference,
    String? notes,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools/$poolId/complete'),
        headers: h,
        body: jsonEncode({
          if (reference != null && reference.isNotEmpty)
            'completed_reference': reference,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        }),
      ),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to complete pool.'),
      statusCode: resp.statusCode,
    );
  }

  Future<ScrapPoolModel> cancelPool(String poolId, {String? reason}) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/pools/$poolId/cancel'),
        headers: h,
        body: jsonEncode({if (reason != null && reason.isNotEmpty) 'reason': reason}),
      ),
    );
    if (resp.statusCode == 200) {
      return ScrapPoolModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to cancel pool.'),
      statusCode: resp.statusCode,
    );
  }

  Future<PoolCollectorMatchResponseModel> fetchPoolRecommendations(
    String poolId,
  ) async {
    final resp = await _authed(
      (h) => _client.get(_uri('/pools/$poolId/recommendations'), headers: h),
    );
    if (resp.statusCode == 200) {
      return PoolCollectorMatchResponseModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to load collector recommendations.'),
      statusCode: resp.statusCode,
    );
  }

  Future<CollectorPoolMatchResponseModel> fetchMyPoolMatches() async {
    final resp = await _authed(
      (h) => _client.get(_uri('/matches/pools'), headers: h),
    );
    if (resp.statusCode == 200) {
      return CollectorPoolMatchResponseModel.fromJson(
        jsonDecode(resp.body) as Map<String, dynamic>,
      );
    }
    throw EcosystemException(
      _extractError(resp, 'Failed to load pool recommendations.'),
      statusCode: resp.statusCode,
    );
  }
}
