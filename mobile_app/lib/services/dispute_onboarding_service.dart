import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/dispute_onboarding_models.dart';
import '../models/user_model.dart';
import 'auth_service.dart';

class DisputeOnboardingException implements Exception {
  final String message;
  final int? statusCode;

  const DisputeOnboardingException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real HTTP client for Unified Dispute Centre & Persistent Role Onboarding.
class DisputeOnboardingService {
  DisputeOnboardingService._();

  static final DisputeOnboardingService instance = DisputeOnboardingService._();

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

  Uri _disputesUri([String path = '']) => AppConstants.apiV1Uri('/disputes$path');
  Uri _onboardingUri() => AppConstants.apiV1Uri('/auth/onboarding');

  Map<String, String> _authHeaders({bool jsonContent = true}) {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const DisputeOnboardingException(
        'Sign in to continue.',
        statusCode: 401,
      );
    }
    return {
      if (jsonContent) 'Content-Type': 'application/json',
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

  static List<MapEntry<String, String>> categoriesForRole(UserRole? role) {
    return switch (role) {
      UserRole.kabadiwala => const [
          MapEntry('household_payment_dispute', 'Household Payment Dispute'),
          MapEntry('incorrect_weight_confirmation', 'Incorrect Weight Confirmation'),
          MapEntry('pickup_cancellation', 'Pickup Cancellation Issue'),
          MapEntry('recycler_payment_delay', 'Recycler Payment Delay'),
          MapEntry('auction_settlement_discrepancy', 'Auction Settlement Discrepancy'),
          MapEntry('pooling_workflow_issue', 'Pooling / Auction Workflow Issue'),
          MapEntry('safety_worker_issue', 'Safety / Worker Problem'),
          MapEntry('other_platform_issue', 'Other Platform Issue'),
        ],
      UserRole.recycler => const [
          MapEntry('auction_award_discrepancy', 'Auction Award Discrepancy'),
          MapEntry('material_quantity_mismatch', 'Material Quantity Mismatch'),
          MapEntry('material_quality_mismatch', 'Material Quality / Grade Mismatch'),
          MapEntry('collector_fulfillment_issue', 'Collector Fulfilment Issue'),
          MapEntry('settlement_discrepancy', 'Settlement Discrepancy'),
          MapEntry('recycler_verification_issue', 'Facility Verification Issue'),
          MapEntry('other_platform_issue', 'Other Platform Issue'),
        ],
      _ => const [
          MapEntry('incorrect_weight', 'Incorrect Weight'),
          MapEntry('incorrect_valuation_rate', 'Incorrect Valuation / Agreed Rate'),
          MapEntry('collector_no_show', 'Collector No-Show'),
          MapEntry('pickup_misconduct', 'Pickup Misconduct'),
          MapEntry('incomplete_pickup', 'Incomplete Pickup'),
          MapEntry('payment_not_received', 'Payment Not Received'),
          MapEntry('payment_amount_mismatch', 'Payment Amount Mismatch'),
          MapEntry('other_platform_issue', 'Other Platform Issue'),
        ],
    };
  }

  Future<List<DisputeCaseModel>> listMyDisputes({
    String? statusFilter,
    String? category,
  }) async {
    final params = <String, String>{};
    if (statusFilter != null && statusFilter.isNotEmpty) {
      params['status_filter'] = statusFilter;
    }
    if (category != null && category.isNotEmpty) {
      params['category'] = category;
    }
    final uri = _disputesUri().replace(
      queryParameters: params.isEmpty ? null : params,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(DisputeCaseModel.fromJson)
            .toList();
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to load disputes.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<DisputeCaseModel> createDispute({
    required String subjectType,
    String? subjectId,
    required String disputeCategory,
    required String title,
    required String description,
    String priority = 'normal',
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _disputesUri(),
          headers: h,
          body: jsonEncode({
            'subject_type': subjectType,
            if (subjectId != null && subjectId.isNotEmpty)
              'subject_id': subjectId,
            'dispute_category': disputeCategory,
            'title': title,
            'description': description,
            'priority': priority,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return DisputeCaseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to submit dispute.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<DisputeCaseModel> getDisputeDetail(String disputeId) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_disputesUri('/$disputeId'), headers: h),
      );
      if (resp.statusCode == 200) {
        return DisputeCaseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to load dispute case.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<DisputeCaseModel> addResponse(String disputeId, String message) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _disputesUri('/$disputeId/responses'),
          headers: h,
          body: jsonEncode({'message': message}),
        ),
      );
      if (resp.statusCode == 200) {
        return DisputeCaseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to submit response.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<DisputeEvidenceModel> uploadEvidence({
    required String disputeId,
    required String evidenceKind,
    required String filename,
    required Uint8List bytes,
    String? caption,
    String? linkedReceiptCode,
    String? linkedPaymentOrderRef,
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        _disputesUri('/$disputeId/evidence'),
      );
      request.headers.addAll(_authHeaders(jsonContent: false));
      request.fields['evidence_kind'] = evidenceKind;
      if (caption != null && caption.trim().isNotEmpty) {
        request.fields['caption'] = caption.trim();
      }
      if (linkedReceiptCode != null && linkedReceiptCode.trim().isNotEmpty) {
        request.fields['linked_receipt_code'] = linkedReceiptCode.trim();
      }
      if (linkedPaymentOrderRef != null &&
          linkedPaymentOrderRef.trim().isNotEmpty) {
        request.fields['linked_payment_order_ref'] = linkedPaymentOrderRef.trim();
      }
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );

      final streamed = await _client
          .send(request)
          .timeout(AppConstants.apiTimeout);
      final resp = await http.Response.fromStream(streamed);
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return DisputeEvidenceModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Evidence upload failed.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<AdminDisputeOverviewModel> fetchAdminDisputes({
    String? statusFilter,
    String? category,
    String? openedByRole,
    String? query,
  }) async {
    final params = <String, String>{};
    if (statusFilter != null && statusFilter.isNotEmpty) {
      params['status_filter'] = statusFilter;
    }
    if (category != null && category.isNotEmpty) {
      params['category'] = category;
    }
    if (openedByRole != null && openedByRole.isNotEmpty) {
      params['opened_by_role'] = openedByRole;
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final uri = _disputesUri('/admin/overview').replace(
      queryParameters: params.isEmpty ? null : params,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        return AdminDisputeOverviewModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to load Admin dispute queue.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<DisputeCaseModel> adminAssignToMe(String disputeId, {String? note}) async {
    return _postDispute(
      '/$disputeId/admin/assign',
      {if (note != null && note.isNotEmpty) 'note': note},
      'Failed to assign dispute.',
    );
  }

  Future<DisputeCaseModel> adminAddInternalNote(String disputeId, String note) async {
    return _postDispute(
      '/$disputeId/admin/notes',
      {'note': note},
      'Failed to save internal note.',
    );
  }

  Future<DisputeCaseModel> adminApplyAction(
    String disputeId, {
    required String status,
    String? awaitingPartyRole,
    String? adminDecisionCode,
    String? resolutionSummary,
    String? requestEvidenceNote,
  }) async {
    return _postDispute(
      '/$disputeId/admin/action',
      {
        'status': status,
        if (awaitingPartyRole != null) 'awaiting_party_role': awaitingPartyRole,
        if (adminDecisionCode != null && adminDecisionCode.isNotEmpty)
          'admin_decision_code': adminDecisionCode,
        if (resolutionSummary != null && resolutionSummary.isNotEmpty)
          'resolution_summary': resolutionSummary,
        if (requestEvidenceNote != null && requestEvidenceNote.isNotEmpty)
          'request_evidence_note': requestEvidenceNote,
      },
      'Failed to update dispute status.',
    );
  }

  Future<DisputeCaseModel> _postDispute(
    String path,
    Map<String, dynamic> body,
    String fallback,
  ) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _disputesUri(path),
          headers: h,
          body: jsonEncode(body),
        ),
      );
      if (resp.statusCode == 200) {
        return DisputeCaseModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, fallback),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<RoleOnboardingStateModel> fetchOnboardingState() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_onboardingUri(), headers: h),
      );
      if (resp.statusCode == 200) {
        return RoleOnboardingStateModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to load onboarding state.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }

  Future<RoleOnboardingStateModel> updateOnboardingState({
    String? toggleStepKey,
    bool? stepCompleted,
    int? lastStepIndex,
    bool? markCompleted,
    bool? markSkipped,
    bool? reset,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.patch(
          _onboardingUri(),
          headers: h,
          body: jsonEncode({
            if (toggleStepKey != null) 'toggle_step_key': toggleStepKey,
            if (stepCompleted != null) 'step_completed': stepCompleted,
            if (lastStepIndex != null) 'last_step_index': lastStepIndex,
            if (markCompleted != null) 'mark_completed': markCompleted,
            if (markSkipped != null) 'mark_skipped': markSkipped,
            if (reset != null) 'reset': reset,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return RoleOnboardingStateModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw DisputeOnboardingException(
        _extractError(resp, 'Failed to update onboarding progress.'),
        statusCode: resp.statusCode,
      );
    } on DisputeOnboardingException {
      rethrow;
    } catch (_) {
      throw DisputeOnboardingException('Could not reach server at $baseUrl.');
    }
  }
}
