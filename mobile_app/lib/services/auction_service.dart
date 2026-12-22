import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/auction_models.dart';
import 'auth_service.dart';
import 'ecosystem_service.dart';

/// HTTP client for Individual & Collective Scrap Auctions (Phase 3).
class AuctionService {
  AuctionService._();

  static final AuctionService instance = AuctionService._();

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
    final base = AppConstants.apiV1Uri('/auctions$suffix');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: query);
  }

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const EcosystemException(
        'Sign in to access scrap auctions.',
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

  Future<AuctionEligibleSourcesModel> fetchEligibleSources() async {
    try {
      final resp = await _authed((h) => _client.get(_uri('/eligible-sources'), headers: h));
      if (resp.statusCode == 200) {
        return AuctionEligibleSourcesModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to load eligible auction sources.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<List<ScrapAuctionModel>> fetchAuctions({
    String? materialCategory,
    String? auctionKind,
    String? status,
    String? city,
    String? minQuantity,
    bool mineOnly = false,
  }) async {
    final query = <String, String>{};
    if (materialCategory != null && materialCategory.isNotEmpty) {
      query['material_category'] = materialCategory;
    }
    if (auctionKind != null && auctionKind.isNotEmpty) {
      query['auction_kind'] = auctionKind;
    }
    if (status != null && status.isNotEmpty) {
      query['status'] = status;
    }
    if (city != null && city.isNotEmpty) {
      query['city'] = city;
    }
    if (minQuantity != null && minQuantity.isNotEmpty) {
      query['min_quantity'] = minQuantity;
    }
    if (mineOnly) {
      query['mine_only'] = 'true';
    }
    try {
      final resp = await _authed((h) => _client.get(_uri('', query), headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .map((e) => ScrapAuctionModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to load scrap auctions.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<ScrapAuctionModel> fetchAuctionDetail(String auctionId) async {
    try {
      final resp = await _authed((h) => _client.get(_uri('/$auctionId'), headers: h));
      if (resp.statusCode == 200) {
        return ScrapAuctionModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to load auction details.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<ScrapAuctionModel> createAuction(Map<String, dynamic> payload) async {
    try {
      final resp = await _authed(
        (h) => _client.post(_uri(''), headers: h, body: jsonEncode(payload)),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return ScrapAuctionModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to create auction.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<ScrapAuctionModel> closeAuction(String auctionId, {String? note}) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/close'),
          headers: h,
          body: jsonEncode({'note': note}),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapAuctionModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to close auction.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<ScrapAuctionModel> cancelAuction(String auctionId, String reason) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/cancel'),
          headers: h,
          body: jsonEncode({'reason': reason}),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapAuctionModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to cancel auction.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<ScrapAuctionModel> markNoAward(String auctionId, {String? note}) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/no-award'),
          headers: h,
          body: jsonEncode({'note': note}),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapAuctionModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to close without award.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<AuctionBidModel> submitOrReviseBid({
    required String auctionId,
    required String bidAmountTotal,
    String? conditionsNote,
    String? pickupWindow,
  }) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/bids'),
          headers: h,
          body: jsonEncode({
            'bid_amount_total': bidAmountTotal,
            if (conditionsNote != null && conditionsNote.isNotEmpty)
              'conditions_note': conditionsNote,
            if (pickupWindow != null && pickupWindow.isNotEmpty)
              'pickup_window': pickupWindow,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return AuctionBidModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to submit sealed bid.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<AuctionBidModel> withdrawBid(String auctionId) async {
    try {
      final resp = await _authed(
        (h) => _client.post(_uri('/$auctionId/bids/withdraw'), headers: h),
      );
      if (resp.statusCode == 200) {
        return AuctionBidModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to withdraw bid.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<ScrapAuctionModel> awardAuction({
    required String auctionId,
    required String winningBidId,
    String? selectionNote,
  }) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/award'),
          headers: h,
          body: jsonEncode({
            'winning_bid_id': winningBidId,
            if (selectionNote != null && selectionNote.isNotEmpty)
              'selection_note': selectionNote,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return ScrapAuctionModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to award auction.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<AuctionAwardModel> updateFulfillment({
    required String auctionId,
    required String fulfillmentStatus,
    String? measuredWeightKg,
    String? disputeNote,
    String? notes,
  }) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/fulfillment'),
          headers: h,
          body: jsonEncode({
            'fulfillment_status': fulfillmentStatus,
            if (measuredWeightKg != null && measuredWeightKg.isNotEmpty)
              'measured_weight_kg': measuredWeightKg,
            if (disputeNote != null && disputeNote.isNotEmpty)
              'dispute_note': disputeNote,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return AuctionAwardModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to update fulfillment status.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<AuctionAwardModel> recordSettlementPayment({
    required String auctionId,
    required String amount,
    required String paymentChannel,
    String? referenceCode,
    bool isVerifiedGateway = false,
    String? notes,
  }) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/payments'),
          headers: h,
          body: jsonEncode({
            'amount': amount,
            'payment_channel': paymentChannel,
            if (referenceCode != null && referenceCode.isNotEmpty)
              'reference_code': referenceCode,
            'is_verified_gateway': isVerifiedGateway,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return AuctionAwardModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to record settlement payment.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<AuctionContributorPayoutModel> confirmContributorPayout({
    required String auctionId,
    required String payoutId,
    required String amount,
    required String paymentChannel,
    String? payoutReference,
  }) async {
    try {
      final resp = await _authed(
        (h) => _client.post(
          _uri('/$auctionId/payouts/$payoutId/confirm'),
          headers: h,
          body: jsonEncode({
            'amount': amount,
            'payment_channel': paymentChannel,
            if (payoutReference != null && payoutReference.isNotEmpty)
              'payout_reference': payoutReference,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return AuctionContributorPayoutModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to confirm contributor payout.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }

  Future<MyAwardsSummaryModel> fetchMyAwards() async {
    try {
      final resp = await _authed((h) => _client.get(_uri('/my-awards'), headers: h));
      if (resp.statusCode == 200) {
        return MyAwardsSummaryModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw EcosystemException(
        _extractError(resp, 'Unable to load awards and payout statements.'),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      throw const EcosystemException('Request timed out.', statusCode: 408);
    }
  }
}
