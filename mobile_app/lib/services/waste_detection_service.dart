import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/waste_detection_result.dart';
import 'auth_service.dart';

/// Abstraction for waste classification backend communication.
///
/// Connects to FastAPI `POST /api/v1/vision/detect`, `GET /api/v1/vision/status`,
/// and `GET /api/v1/waste/categories`.
abstract class WasteDetectionClient {
  String get baseUrl;

  Future<VisionModelStatus?> fetchVisionStatus();

  Future<WasteDetectionResponse> analyzeWasteImage({
    required Uint8List imageBytes,
    required String fileName,
  });

  Future<List<WasteCategoryInfo>> fetchSupportedCategories();
}

/// Optional interface for persisting human confirmation/correction on a saved VisionScan.
abstract class VisionScanConfirmationClient {
  Future<VisionScanConfirmationResult> confirmVisionScan({
    required String scanId,
    required VisionScanConfirmRequest request,
  });
}

/// HTTP client connecting KabadiSetu mobile/web app to the FastAPI AI Vision API.
class WasteDetectionService
    implements WasteDetectionClient, VisionScanConfirmationClient {
  @override
  final String baseUrl;
  final String predictionEndpointPath;
  final http.Client _httpClient;
  final Duration timeout;
  final Duration detectTimeout;

  WasteDetectionService({
    String? baseUrl,
    String? predictionEndpointPath,
    http.Client? httpClient,
    Duration? timeout,
    Duration? detectTimeout,
  })  : baseUrl = AppConstants.normalizeBaseUrl(
          baseUrl ?? AppConstants.apiBaseUrl,
        ),
        predictionEndpointPath = predictionEndpointPath ??
            const String.fromEnvironment(
              'WASTE_DETECT_PATH',
              defaultValue: '${AppConstants.apiV1Prefix}/vision/detect',
            ),
        _httpClient = httpClient ?? http.Client(),
        timeout = timeout ?? AppConstants.apiTimeout,
        detectTimeout = detectTimeout ??
            timeout ??
            AppConstants.visionDetectTimeout;

  String get _detectEndpoint => '$baseUrl$predictionEndpointPath';
  String get _statusEndpoint =>
      AppConstants.apiV1Uri('/vision/status', baseUrl: baseUrl).toString();
  String get _categoriesEndpoint =>
      AppConstants.apiV1Uri('/waste/categories', baseUrl: baseUrl).toString();

  @override
  Future<VisionModelStatus?> fetchVisionStatus() async {
    try {
      final response =
          await _httpClient.get(Uri.parse(_statusEndpoint)).timeout(timeout);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return VisionModelStatus.fromJson(decoded);
        }
      }
    } catch (_) {
      // Backend offline or status unreachable; caller handles null gracefully.
    }
    return null;
  }

  @override
  Future<WasteDetectionResponse> analyzeWasteImage({
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    if (imageBytes.isEmpty) {
      return WasteDetectionResponse(
        status: WasteDetectionStatus.error,
        message: 'Selected image data is empty. Please choose another image.',
        endpointUrl: _detectEndpoint,
      );
    }

    try {
      final uri = Uri.parse(_detectEndpoint);
      final request = http.MultipartRequest('POST', uri);
      final token = AuthService.instance.accessToken;
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      request.files.add(
          http.MultipartFile.fromBytes(
            'file',
            imageBytes,
            filename: fileName.isEmpty ? 'waste_scan.jpg' : fileName,
          ),
        );

      final streamedResponse =
          await _httpClient.send(request).timeout(detectTimeout);
      final response =
          await http.Response.fromStream(streamedResponse).timeout(detectTimeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final result = WasteDetectionResult.fromJson(decoded);
          return WasteDetectionResponse(
            status: WasteDetectionStatus.success,
            result: result,
            message: result.hasDetections
                ? 'Detected ${result.detectionCount} item(s) via backend AI.'
                : 'Scan complete. No waste objects detected.',
            endpointUrl: _detectEndpoint,
          );
        }

        return WasteDetectionResponse(
          status: WasteDetectionStatus.error,
          message: 'Received an unexpected response format from the backend.',
          technicalDetail: 'Expected a JSON object from $_detectEndpoint.',
          endpointUrl: _detectEndpoint,
        );
      }

      final _ParsedErrorDetail errorDetail = _parseFastApiError(response.body);

      if (response.statusCode == 503 ||
          errorDetail.errorCode == 'model_not_configured') {
        return WasteDetectionResponse(
          status: WasteDetectionStatus.modelNotConfigured,
          message: errorDetail.message ?? 'AI model is not configured yet.',
          technicalDetail:
              'HTTP ${response.statusCode} at $_detectEndpoint (${errorDetail.errorCode ?? 'service_unavailable'})',
          expectedWeightsPath:
              errorDetail.expectedWeightsPath ?? 'ai_vision/models/best.pt',
          endpointUrl: _detectEndpoint,
        );
      }

      if (response.statusCode == 504) {
        return WasteDetectionResponse(
          status: WasteDetectionStatus.timeout,
          message: errorDetail.message ??
              'AI detection timed out on the server. Please retry.',
          technicalDetail: 'HTTP 504 at $_detectEndpoint',
          endpointUrl: _detectEndpoint,
        );
      }

      if (response.statusCode == 404 ||
          response.statusCode == 405 ||
          response.statusCode == 501) {
        return WasteDetectionResponse(
          status: WasteDetectionStatus.backendUnavailable,
          message: 'AI vision endpoint was not found on the configured backend.',
          technicalDetail: 'HTTP ${response.statusCode} at $_detectEndpoint',
          endpointUrl: _detectEndpoint,
        );
      }

      return WasteDetectionResponse(
        status: WasteDetectionStatus.error,
        message: errorDetail.message ??
            'The server returned an error while processing the image (HTTP ${response.statusCode}).',
        technicalDetail: response.body.isNotEmpty ? response.body : null,
        endpointUrl: _detectEndpoint,
      );
    } on TimeoutException {
      return WasteDetectionResponse(
        status: WasteDetectionStatus.timeout,
        message:
            'Request timed out after ${detectTimeout.inSeconds} seconds while waiting for AI recognition. Check server connection or try a smaller photo.',
        technicalDetail: 'Timeout reaching $_detectEndpoint',
        endpointUrl: _detectEndpoint,
      );
    } on http.ClientException catch (e) {
      return WasteDetectionResponse(
        status: WasteDetectionStatus.backendUnavailable,
        message: 'Could not reach the KabadiSetu backend server.',
        technicalDetail: '${e.message} ($_detectEndpoint)',
        endpointUrl: _detectEndpoint,
      );
    } on FormatException catch (e) {
      return WasteDetectionResponse(
        status: WasteDetectionStatus.error,
        message: 'Received invalid detection data from the server.',
        technicalDetail: e.message,
        endpointUrl: _detectEndpoint,
      );
    } catch (e) {
      return WasteDetectionResponse(
        status: WasteDetectionStatus.backendUnavailable,
        message: 'AI recognition service is currently unavailable.',
        technicalDetail: e.toString(),
        endpointUrl: _detectEndpoint,
      );
    }
  }

  @override
  Future<List<WasteCategoryInfo>> fetchSupportedCategories() async {
    try {
      final response =
          await _httpClient.get(Uri.parse(_categoriesEndpoint)).timeout(timeout);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['categories'] is List) {
          return (decoded['categories'] as List)
              .whereType<Map<String, dynamic>>()
              .map(WasteCategoryInfo.fromJson)
              .toList();
        }
      }
    } catch (_) {
      // Falls back gracefully to documented GET /api/v1/waste/categories schema.
    }
    return WasteCategoryInfo.supportedCategories;
  }

  @override
  Future<VisionScanConfirmationResult> confirmVisionScan({
    required String scanId,
    required VisionScanConfirmRequest request,
  }) async {
    final uri = AppConstants.apiV1Uri(
      '/vision/scans/$scanId/confirm',
      baseUrl: baseUrl,
    );
    final headers = <String, String>{
      'Content-Type': 'application/json',
    };
    final token = AuthService.instance.accessToken;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final response = await _httpClient
        .post(uri, headers: headers, body: jsonEncode(request.toJson()))
        .timeout(timeout);

    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return VisionScanConfirmationResult.fromJson(decoded);
      }
      throw const FormatException('Invalid confirmation response payload.');
    }

    final parsed = _parseFastApiError(response.body);
    throw Exception(
      parsed.message ??
          'Failed to save confirmation (HTTP ${response.statusCode}).',
    );
  }

  _ParsedErrorDetail _parseFastApiError(String body) {
    if (body.trim().isEmpty) return const _ParsedErrorDetail();
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is Map<String, dynamic>) {
          return _ParsedErrorDetail(
            errorCode: detail['error_code'] as String?,
            message: detail['message'] as String?,
            expectedWeightsPath: detail['expected_weights_path'] as String?,
          );
        }
        if (detail is String && detail.trim().isNotEmpty) {
          return _ParsedErrorDetail(message: detail.trim());
        }
      }
    } catch (_) {
      // Ignore non-JSON body.
    }
    return const _ParsedErrorDetail();
  }
}

class _ParsedErrorDetail {
  final String? errorCode;
  final String? message;
  final String? expectedWeightsPath;

  const _ParsedErrorDetail({
    this.errorCode,
    this.message,
    this.expectedWeightsPath,
  });
}
