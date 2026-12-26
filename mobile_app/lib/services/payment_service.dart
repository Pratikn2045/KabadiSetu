import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/payment_receipt_models.dart';
import 'auth_service.dart';

class PaymentApiException implements Exception {
  final String message;
  final int? statusCode;

  const PaymentApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Real HTTP client for Direct Payer-to-Payee Payments & Immutable Digital Receipts.
class PaymentService {
  PaymentService._();

  static final PaymentService instance = PaymentService._();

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

  Uri _paymentsUri([String path = '']) => AppConstants.apiV1Uri('/payments$path');
  Uri _receiptsUri([String path = '']) => AppConstants.apiV1Uri('/receipts$path');

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const PaymentApiException(
        'Sign in to manage payments or receipts.',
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

  Future<GatewayCapabilitiesModel> fetchCapabilities() async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_paymentsUri('/capabilities'), headers: h),
      );
      if (resp.statusCode == 200) {
        return GatewayCapabilitiesModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to fetch gateway status.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<List<PaymentOrderModel>> listMyOrders({
    String? settlementType,
    String? paymentStatus,
  }) async {
    final query = <String, String>{};
    if (settlementType != null && settlementType.isNotEmpty) {
      query['settlement_type'] = settlementType;
    }
    if (paymentStatus != null && paymentStatus.isNotEmpty) {
      query['payment_status'] = paymentStatus;
    }
    final uri = _paymentsUri('/orders').replace(
      queryParameters: query.isEmpty ? null : query,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(PaymentOrderModel.fromJson)
            .toList();
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to load payment orders.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<PaymentOrderModel> initiateOrder({
    required String settlementType,
    String? transactionId,
    String? auctionAwardId,
    required String paymentMethod,
    double? amountInr,
    String? externalReference,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _paymentsUri('/orders'),
          headers: h,
          body: jsonEncode({
            'settlement_type': settlementType,
            if (transactionId != null) 'transaction_id': transactionId,
            if (auctionAwardId != null) 'auction_award_id': auctionAwardId,
            'payment_method': paymentMethod,
            if (amountInr != null) 'amount_inr': amountInr,
            if (externalReference != null && externalReference.isNotEmpty)
              'external_reference': externalReference,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return PaymentOrderModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to initiate payment order.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<PaymentOrderModel> runSandboxCheckout({
    required String orderId,
    String outcome = 'paid',
    String? failureReason,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _paymentsUri('/orders/$orderId/sandbox-checkout'),
          headers: h,
          body: jsonEncode({
            'outcome': outcome,
            if (failureReason != null && failureReason.isNotEmpty)
              'failure_reason': failureReason,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return PaymentOrderModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Sandbox checkout step failed.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<PaymentOrderModel> verifyGatewayOrder({
    required String orderId,
    required String providerOrderId,
    required String providerPaymentId,
    required String providerSignature,
    double? paidAmountInr,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _paymentsUri('/orders/$orderId/verify'),
          headers: h,
          body: jsonEncode({
            'provider_order_id': providerOrderId,
            'provider_payment_id': providerPaymentId,
            'provider_signature': providerSignature,
            if (paidAmountInr != null) 'paid_amount_inr': paidAmountInr,
            'currency': 'INR',
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return PaymentOrderModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Gateway payment verification failed.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<PaymentOrderModel> confirmManualPayment({
    required String orderId,
    String? externalReference,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _paymentsUri('/orders/$orderId/confirm-manual'),
          headers: h,
          body: jsonEncode({
            if (externalReference != null && externalReference.isNotEmpty)
              'external_reference': externalReference,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 200) {
        return PaymentOrderModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Could not confirm manual payment.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<PaymentOrderModel> cancelOrder(String orderId, {String? reason}) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _paymentsUri('/orders/$orderId/cancel'),
          headers: h,
          body: jsonEncode({if (reason != null) 'reason': reason}),
        ),
      );
      if (resp.statusCode == 200) {
        return PaymentOrderModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to cancel order.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<PaymentOrderModel> adminRefundOrder(String orderId, {String? reason}) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _paymentsUri('/orders/$orderId/refund'),
          headers: h,
          body: jsonEncode({if (reason != null) 'reason': reason}),
        ),
      );
      if (resp.statusCode == 200) {
        return PaymentOrderModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to refund order.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<AdminPaymentOverviewModel> fetchAdminPaymentsOverview({
    String? statusFilter,
    String? query,
  }) async {
    final params = <String, String>{};
    if (statusFilter != null && statusFilter.isNotEmpty) {
      params['status_filter'] = statusFilter;
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final uri = _paymentsUri('/admin/overview').replace(
      queryParameters: params.isEmpty ? null : params,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        return AdminPaymentOverviewModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to load payment monitoring overview.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<List<DigitalReceiptModel>> listReceipts({
    String? receiptType,
    String? query,
  }) async {
    final params = <String, String>{};
    if (receiptType != null && receiptType.isNotEmpty) {
      params['receipt_type'] = receiptType;
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final uri = _receiptsUri().replace(
      queryParameters: params.isEmpty ? null : params,
    );
    try {
      final resp = await _authedRequest((h) => _client.get(uri, headers: h));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(DigitalReceiptModel.fromJson)
            .toList();
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to load digital receipts.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<DigitalReceiptModel> issuePickupReceipt(String pickupId) =>
      _postReceipt('/pickup/$pickupId', 'Failed to generate pickup receipt.');

  Future<DigitalReceiptModel> issueWeighmentReceipt(String pickupId) =>
      _postReceipt('/weighment/$pickupId', 'Failed to generate weighment receipt.');

  Future<DigitalReceiptModel> issueTransactionPaymentReceipt(String txId) =>
      _postReceipt(
        '/payment/transaction/$txId',
        'Failed to generate transaction receipt.',
      );

  Future<DigitalReceiptModel> issueAuctionPaymentReceipt(String awardId) =>
      _postReceipt(
        '/payment/auction/$awardId',
        'Failed to generate auction payment receipt.',
      );

  Future<DigitalReceiptModel> issueValuationEstimateReceipt({
    required String materialName,
    required double weightKg,
    required double indicativeRateInr,
    required double estimatedAmountInr,
    String? grade,
    String? city,
    String? notes,
  }) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(
          _receiptsUri('/valuation-estimate'),
          headers: h,
          body: jsonEncode({
            'material_name': materialName,
            'weight_kg': weightKg,
            'indicative_rate_inr': indicativeRateInr,
            'estimated_amount_inr': estimatedAmountInr,
            if (grade != null && grade.isNotEmpty) 'grade': grade,
            if (city != null && city.isNotEmpty) 'city': city,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return DigitalReceiptModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to save valuation estimate receipt.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<DigitalReceiptModel> _postReceipt(String path, String fallback) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.post(_receiptsUri(path), headers: h),
      );
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        return DigitalReceiptModel.fromJson(
          jsonDecode(resp.body) as Map<String, dynamic>,
        );
      }
      throw PaymentApiException(
        _extractError(resp, fallback),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }

  Future<String> fetchReceiptHtml(String receiptCode) async {
    try {
      final resp = await _authedRequest(
        (h) => _client.get(_receiptsUri('/$receiptCode/html'), headers: h),
      );
      if (resp.statusCode == 200) {
        return resp.body;
      }
      throw PaymentApiException(
        _extractError(resp, 'Failed to fetch printable receipt HTML.'),
        statusCode: resp.statusCode,
      );
    } on PaymentApiException {
      rethrow;
    } catch (_) {
      throw PaymentApiException('Could not reach server at $baseUrl.');
    }
  }
}
