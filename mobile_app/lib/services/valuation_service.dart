import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/valuation_models.dart';
import '../services/waste_detection_service.dart';

/// Abstraction for scrap valuation rates and calculation APIs.
///
/// Backend audit note: `backend/app/api/v1/` currently exposes `GET /api/v1/waste/categories`
/// and `GET /api/v1/kabadi-ai/status`. Dedicated scrap rate / valuation endpoints
/// (`GET /api/v1/valuation/rates` and `POST /api/v1/valuation/calculate`) are not yet
/// implemented; this interface handles live pricing cleanly when added and never
/// fabricates market prices when unavailable.
abstract class ValuationClient {
  String get baseUrl;

  Future<ValuationCatalogResponse> fetchMaterialsAndRates();

  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  });
}

/// Extended Phase 6 valuation interface supporting expenses, contamination & manual fallback.
abstract class DetailedValuationClient implements ValuationClient {
  Future<ValuationCalculationResponse> calculateDetailedValuation(
    ValuationCalculationRequest request,
  );
}

/// HTTP implementation of [ValuationClient] using configurable [AppConstants.apiBaseUrl]
/// and reusing [WasteDetectionService] for fallback backend category discovery.
class ValuationService implements ValuationClient, DetailedValuationClient {
  @override
  final String baseUrl;
  final http.Client _httpClient;
  final WasteDetectionClient _wasteService;
  final Duration timeout;

  ValuationService({
    String? baseUrl,
    http.Client? httpClient,
    WasteDetectionClient? wasteService,
    Duration? timeout,
  })  : baseUrl = AppConstants.normalizeBaseUrl(
          baseUrl ?? AppConstants.apiBaseUrl,
        ),
        _httpClient = httpClient ?? http.Client(),
        _wasteService = wasteService ??
            WasteDetectionService(
              baseUrl: baseUrl,
              httpClient: httpClient,
              timeout: timeout,
            ),
        timeout = timeout ?? AppConstants.apiTimeout;

  String get _ratesEndpoint =>
      AppConstants.apiV1Uri('/valuation/rates', baseUrl: baseUrl).toString();
  String get _calculateEndpoint =>
      AppConstants.apiV1Uri('/valuation/calculate', baseUrl: baseUrl)
          .toString();

  @override
  Future<ValuationCatalogResponse> fetchMaterialsAndRates() async {
    try {
      final response =
          await _httpClient.get(Uri.parse(_ratesEndpoint)).timeout(timeout);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['materials'] is List) {
          final materials = (decoded['materials'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ValuationMaterialOption.fromJson)
              .toList();

          if (materials.isNotEmpty) {
            final hasPrices = materials.any((m) => m.hasRate);
            return ValuationCatalogResponse(
              materials: materials,
              hasPricingConfigured: hasPrices,
              message: hasPrices
                  ? 'Live scrap rates loaded from backend.'
                  : 'Categories loaded; no active scrap rates configured.',
              endpointUrl: _ratesEndpoint,
            );
          }
        }
      }
    } catch (_) {
      // Fall through cleanly to documented GET /api/v1/waste/categories discovery.
    }

    // Load actual backend-supported categories (with schema fallback) without fake prices.
    final categories = await _wasteService.fetchSupportedCategories();
    final categoryMaterials =
        categories.map(ValuationMaterialOption.fromCategory).toList();

    return ValuationCatalogResponse(
      materials: categoryMaterials,
      hasPricingConfigured: false,
      message:
          'Backend scrap pricing endpoint is not available yet. Showing supported waste categories only.',
      endpointUrl: _ratesEndpoint,
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  }) {
    return calculateDetailedValuation(
      ValuationCalculationRequest(
        material: material,
        quantityKg: quantityKg,
        quality: quality,
      ),
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateDetailedValuation(
    ValuationCalculationRequest request,
  ) async {
    final material = request.material;
    final quantityKg = request.quantityKg;
    final quality = request.quality;

    if (quantityKg <= 0) {
      return ValuationCalculationResponse(
        status: ValuationResponseStatus.error,
        message: 'Quantity must be greater than 0 kg.',
        endpointUrl: _calculateEndpoint,
      );
    }

    try {
      final payload = request.toJson();

      final response = await _httpClient
          .post(
            Uri.parse(_calculateEndpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final estimate = ValuationEstimate.fromJson(decoded);
          return ValuationCalculationResponse(
            status: ValuationResponseStatus.success,
            estimate: estimate,
            message: 'Estimated value calculated from backend pricing.',
            endpointUrl: _calculateEndpoint,
          );
        }

        return ValuationCalculationResponse(
          status: ValuationResponseStatus.error,
          message: 'Received an unexpected response format from pricing service.',
          technicalDetail: 'Expected JSON object from $_calculateEndpoint.',
          endpointUrl: _calculateEndpoint,
        );
      }

      if (response.statusCode == 404 ||
          response.statusCode == 405 ||
          response.statusCode == 501 ||
          response.statusCode == 503 ||
          ((response.statusCode == 400 || response.statusCode == 422) &&
              (response.body.toLowerCase().contains('manual_rate_per_kg') ||
                  response.body.toLowerCase().contains('expired') ||
                  response.body.toLowerCase().contains('no active')))) {
        // Only compute client-side if backend rates catalog actually supplied a live rate
        // and no advanced expense/manual calculation was blocked on the server.
        if (material.ratePerKg != null &&
            request.manualRatePerKg == null &&
            (response.statusCode == 404 ||
                response.statusCode == 405 ||
                response.statusCode == 501 ||
                response.statusCode == 503)) {
          return _computeFromLiveCatalogRate(material, quantityKg, quality);
        }

        String unavailableMsg =
            'Scrap pricing calculation is currently unavailable because no active non-expired market rate is configured.';
        try {
          final parsed = jsonDecode(response.body);
          if (parsed is Map<String, dynamic> && parsed['detail'] is String) {
            unavailableMsg = parsed['detail'] as String;
          }
        } catch (_) {}

        return ValuationCalculationResponse(
          status: ValuationResponseStatus.pricingUnavailable,
          message: unavailableMsg,
          technicalDetail: 'HTTP ${response.statusCode} at $_calculateEndpoint',
          endpointUrl: _calculateEndpoint,
        );
      }

      return ValuationCalculationResponse(
        status: ValuationResponseStatus.error,
        message:
            'Unable to calculate scrap value (HTTP ${response.statusCode}).',
        technicalDetail: response.body.isNotEmpty ? response.body : null,
        endpointUrl: _calculateEndpoint,
      );
    } on TimeoutException {
      return ValuationCalculationResponse(
        status: ValuationResponseStatus.pricingUnavailable,
        message:
            'Pricing service timed out after ${timeout.inSeconds} seconds.',
        technicalDetail: 'Timeout reaching $_calculateEndpoint',
        endpointUrl: _calculateEndpoint,
      );
    } on http.ClientException catch (e) {
      if (material.ratePerKg != null) {
        return _computeFromLiveCatalogRate(material, quantityKg, quality);
      }
      return ValuationCalculationResponse(
        status: ValuationResponseStatus.pricingUnavailable,
        message: 'Scrap pricing service is currently offline or unreachable.',
        technicalDetail: '${e.message} ($_calculateEndpoint)',
        endpointUrl: _calculateEndpoint,
      );
    } on FormatException catch (e) {
      return ValuationCalculationResponse(
        status: ValuationResponseStatus.error,
        message: 'Received malformed pricing data from the backend.',
        technicalDetail: e.message,
        endpointUrl: _calculateEndpoint,
      );
    } catch (e) {
      return ValuationCalculationResponse(
        status: ValuationResponseStatus.pricingUnavailable,
        message: 'Scrap pricing is currently unavailable.',
        technicalDetail: e.toString(),
        endpointUrl: _calculateEndpoint,
      );
    }
  }

  ValuationCalculationResponse _computeFromLiveCatalogRate(
    ValuationMaterialOption material,
    double quantityKg,
    QualityConditionOption? quality,
  ) {
    final rate = material.ratePerKg!;
    final multiplier = quality?.multiplier ?? 1.0;
    final total = ValuationEstimate.computeTotal(
      quantityKg: quantityKg,
      ratePerKg: rate,
      qualityMultiplier: multiplier,
    );

    return ValuationCalculationResponse(
      status: ValuationResponseStatus.success,
      estimate: ValuationEstimate(
        materialName: material.name,
        quantityKg: quantityKg,
        ratePerKg: rate,
        estimatedTotal: total,
        currency: material.currency,
        pricingSource: material.pricingSource ?? 'Backend Rate Catalog',
        lastUpdated: material.lastUpdated,
        qualityLabel: quality?.label,
        qualityMultiplier: quality?.multiplier,
      ),
      message: 'Calculated using backend rate catalog.',
      endpointUrl: _ratesEndpoint,
    );
  }
}
