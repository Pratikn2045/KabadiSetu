import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/negotiation_models.dart';
import 'auth_service.dart';

class NegotiationException implements Exception {
  final String message;
  final int? statusCode;

  const NegotiationException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

abstract class NegotiationClient {
  Future<NegotiationRecommendResponseModel> recommend(
    NegotiationRecommendRequestModel request,
  );
}

class NegotiationService implements NegotiationClient {
  final String baseUrl;
  final http.Client _httpClient;
  final Duration timeout;

  NegotiationService({
    String? baseUrl,
    http.Client? httpClient,
    Duration? timeout,
  })  : baseUrl = AppConstants.normalizeBaseUrl(
          baseUrl ?? AppConstants.apiBaseUrl,
        ),
        _httpClient = httpClient ?? http.Client(),
        timeout = timeout ?? AppConstants.apiTimeout;

  String get _recommendEndpoint =>
      AppConstants.apiV1Uri('/negotiation/recommend', baseUrl: baseUrl)
          .toString();

  @override
  Future<NegotiationRecommendResponseModel> recommend(
    NegotiationRecommendRequestModel request,
  ) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
    };
    final token = AuthService.instance.accessToken;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final response = await _httpClient
          .post(
            Uri.parse(_recommendEndpoint),
            headers: headers,
            body: jsonEncode(request.toJson()),
          )
          .timeout(timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return NegotiationRecommendResponseModel.fromJson(decoded);
        }
        throw const NegotiationException(
          'Invalid JSON payload returned by negotiation endpoint.',
        );
      }

      String detail = 'Unable to calculate smart negotiation analysis (HTTP ${response.statusCode}).';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
          detail = decoded['detail'].toString();
        }
      } catch (_) {}

      throw NegotiationException(detail, statusCode: response.statusCode);
    } on NegotiationException {
      rethrow;
    } catch (e) {
      throw NegotiationException('Failed to reach negotiation engine: $e');
    }
  }
}
