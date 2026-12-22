import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/valuation_models.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/providers/valuation_controller.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/valuation_service.dart';
import 'package:mobile_app/services/waste_detection_service.dart';

class _StubWasteClient implements WasteDetectionClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8000';

  @override
  Future<VisionModelStatus?> fetchVisionStatus() async => null;

  @override
  Future<WasteDetectionResponse> analyzeWasteImage({
    required imageBytes,
    required String fileName,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<List<WasteCategoryInfo>> fetchSupportedCategories() async {
    return WasteCategoryInfo.supportedCategories;
  }
}

class _FakeValuationClient implements ValuationClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8000';

  final Future<ValuationCatalogResponse> Function()? catalogHandler;
  final Future<ValuationCalculationResponse> Function(
    ValuationMaterialOption material,
    double quantityKg,
    QualityConditionOption? quality,
  )? calculateHandler;

  _FakeValuationClient({this.catalogHandler, this.calculateHandler});

  @override
  Future<ValuationCatalogResponse> fetchMaterialsAndRates() async {
    if (catalogHandler != null) return catalogHandler!();
    return ValuationCatalogResponse(
      materials: WasteCategoryInfo.supportedCategories
          .map(ValuationMaterialOption.fromCategory)
          .toList(),
      hasPricingConfigured: false,
      message: 'Backend pricing not active',
      endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/rates',
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  }) async {
    if (calculateHandler != null) {
      return calculateHandler!(material, quantityKg, quality);
    }
    return const ValuationCalculationResponse(
      status: ValuationResponseStatus.pricingUnavailable,
      message: 'Scrap pricing calculation is currently unavailable.',
      endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/calculate',
    );
  }
}

void main() {
  group('Phase 2D: Quantity Validation & Arithmetic Tests', () {
    test('Validates empty, non-numeric, zero, negative, and excessive weights', () {
      expect(
        ValuationController.validateQuantityText(''),
        'Please enter quantity in kilograms.',
      );
      expect(
        ValuationController.validateQuantityText('   '),
        'Please enter quantity in kilograms.',
      );
      expect(
        ValuationController.validateQuantityText('abc'),
        'Enter a valid numeric weight (e.g., 2.5).',
      );
      expect(
        ValuationController.validateQuantityText('0'),
        'Quantity must be greater than 0 kg.',
      );
      expect(
        ValuationController.validateQuantityText('-3.5'),
        'Quantity must be greater than 0 kg.',
      );
      expect(
        ValuationController.validateQuantityText('10001'),
        'Quantity cannot exceed 10,000 kg per calculation.',
      );
      expect(ValuationController.validateQuantityText('2.5'), isNull);
    });

    test('Computes exact arithmetic (Quantity × Rate × Multiplier)', () {
      expect(
        ValuationEstimate.computeTotal(quantityKg: 5.0, ratePerKg: 18.0),
        90.0,
      );
      expect(
        ValuationEstimate.computeTotal(
          quantityKg: 2.5,
          ratePerKg: 40.0,
          qualityMultiplier: 1.15,
        ),
        115.0,
      );
      expect(
        ValuationEstimate.computeTotal(quantityKg: 1.234, ratePerKg: 15.55),
        19.19,
      );
    });
  });

  group('Phase 2D: ValuationService API Parsing & Fallback Tests', () {
    test('Parses live rates & calculate endpoint responses', () async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/valuation/rates')) {
          return http.Response(
            jsonEncode({
              'materials': [
                {
                  'id': 'pet_plastic',
                  'name': 'PET Plastic',
                  'category_id': 'plastic',
                  'recyclable': true,
                  'rate_per_kg': 22.5,
                  'currency': 'INR',
                  'pricing_source': 'Pune Scrap Index',
                  'last_updated': '2026-12-05T10:30:00Z',
                  'quality_multipliers': [
                    {'id': 'clean', 'label': 'Clean & Sorted', 'multiplier': 1.1},
                    {'id': 'mixed', 'label': 'Mixed', 'multiplier': 0.9},
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/valuation/calculate')) {
          return http.Response(
            jsonEncode({
              'material_name': 'PET Plastic',
              'quantity_kg': 4.0,
              'rate_per_kg': 22.5,
              'estimated_total': 99.0,
              'currency': 'INR',
              'pricing_source': 'Pune Scrap Index',
              'last_updated': '2026-12-05T10:30:00Z',
              'quality_label': 'Clean & Sorted',
              'quality_multiplier': 1.1,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final service = ValuationService(
        baseUrl: 'http://127.0.0.1:8000',
        httpClient: mockHttp,
        wasteService: _StubWasteClient(),
      );

      final catalog = await service.fetchMaterialsAndRates();
      expect(catalog.hasPricingConfigured, isTrue);
      expect(catalog.materials.length, 1);
      expect(catalog.materials.first.name, 'PET Plastic');
      expect(catalog.materials.first.hasQualityOptions, isTrue);

      final calc = await service.calculateValuation(
        material: catalog.materials.first,
        quantityKg: 4.0,
        quality: catalog.materials.first.qualityOptions.first,
      );
      expect(calc.isSuccess, isTrue);
      expect(calc.estimate!.estimatedTotal, 99.0);
      expect(calc.estimate!.pricingSource, 'Pune Scrap Index');
      expect(calc.estimate!.qualityMultiplier, 1.1);
    });

    test('Falls back to backend categories without fake prices when /valuation/rates returns 404',
        () async {
      final mockHttp = MockClient(
        (_) async => http.Response('{"detail": "Not Found"}', 404),
      );
      final service = ValuationService(
        baseUrl: 'http://127.0.0.1:8000',
        httpClient: mockHttp,
        wasteService: _StubWasteClient(),
      );

      final catalog = await service.fetchMaterialsAndRates();
      expect(catalog.hasPricingConfigured, isFalse);
      expect(catalog.materials.length, 6);
      expect(catalog.materials.every((m) => m.ratePerKg == null), isTrue);

      final calc = await service.calculateValuation(
        material: catalog.materials.first,
        quantityKg: 3.0,
      );
      expect(calc.isSuccess, isFalse);
      expect(calc.isPricingUnavailable, isTrue);
      expect(calc.estimate, isNull);
    });

    test('Returns error on HTTP 500 or malformed JSON response', () async {
      final errorService = ValuationService(
        httpClient: MockClient((_) async => http.Response('Internal Error', 500)),
        wasteService: _StubWasteClient(),
      );
      final errResp = await errorService.calculateValuation(
        material: const ValuationMaterialOption(
          id: 'plastic',
          name: 'Plastic',
          categoryId: 'plastic',
          recyclable: true,
        ),
        quantityKg: 2.0,
      );
      expect(errResp.status, ValuationResponseStatus.error);

      final malformedService = ValuationService(
        httpClient: MockClient((_) async => http.Response('{"invalid": 1}', 200)),
        wasteService: _StubWasteClient(),
      );
      final malformedResp = await malformedService.calculateValuation(
        material: const ValuationMaterialOption(
          id: 'plastic',
          name: 'Plastic',
          categoryId: 'plastic',
          recyclable: true,
        ),
        quantityKg: 2.0,
      );
      expect(malformedResp.status, ValuationResponseStatus.error);
    });
  });

  group('Phase 2D: ValuationScreen UI & Responsive Tests', () {
    testWidgets('Shows loading state, validation errors, and unavailable state cleanly',
        (WidgetTester tester) async {
      final catalogCompleter = Completer<ValuationCatalogResponse>();
      final client = _FakeValuationClient(
        catalogHandler: () => catalogCompleter.future,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ValuationScreen(valuationClient: client),
        ),
      );
      await tester.pump();

      expect(find.text('Loading material categories...'), findsOneWidget);

      catalogCompleter.complete(
        ValuationCatalogResponse(
          materials: WasteCategoryInfo.supportedCategories
              .map(ValuationMaterialOption.fromCategory)
              .toList(),
          hasPricingConfigured: false,
          message: 'Unavailable',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/rates',
        ),
      );
      await tester.pumpAndSettle();

      // Quality selector must NOT appear when backend doesn't supply multipliers
      expect(find.text('Material Condition / Quality'), findsNothing);

      // Tapping Calculate with empty weight shows validation message
      await tester.ensureVisible(find.text('Calculate Value'));
      await tester.tap(find.text('Calculate Value'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter quantity in kilograms.'), findsOneWidget);

      // Enter valid weight -> triggers backend unavailable state (zero fake prices)
      await tester.enterText(find.byType(TextFormField), '4.5');
      await tester.ensureVisible(find.text('Calculate Value'));
      await tester.tap(find.text('Calculate Value'));
      await tester.pumpAndSettle();

      expect(find.text('Backend Pricing Currently Unavailable'), findsOneWidget);

      // Tap Clear resets form & outcome
      await tester.ensureVisible(find.text('Clear'));
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Backend Pricing Currently Unavailable'), findsNothing);
    });

    testWidgets(
        'Displays live calculation breakdown, quality selector, disclaimer, and Calculate Another Estimate',
        (WidgetTester tester) async {
      final client = _FakeValuationClient(
        catalogHandler: () async => ValuationCatalogResponse(
          materials: [
            ValuationMaterialOption(
              id: 'copper',
              name: 'Copper',
              categoryId: 'metal',
              recyclable: true,
              ratePerKg: 520.0,
              currency: 'INR',
              pricingSource: 'KabadiSetu Verified Rate Table',
              lastUpdated: DateTime.utc(2026, 12, 5, 12, 0),
              qualityOptions: const [
                QualityConditionOption(
                  id: 'clean',
                  label: 'Clean Copper Wire',
                  multiplier: 1.0,
                ),
              ],
            ),
          ],
          hasPricingConfigured: true,
          message: 'Active',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/rates',
        ),
        calculateHandler: (material, qty, quality) async =>
            ValuationCalculationResponse(
          status: ValuationResponseStatus.success,
          message: 'OK',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/calculate',
          estimate: ValuationEstimate(
            materialName: material.name,
            quantityKg: qty,
            ratePerKg: material.ratePerKg!,
            estimatedTotal: ValuationEstimate.computeTotal(
              quantityKg: qty,
              ratePerKg: material.ratePerKg!,
              qualityMultiplier: quality?.multiplier ?? 1.0,
            ),
            currency: 'INR',
            pricingSource: 'KabadiSetu Verified Rate Table',
            lastUpdated: DateTime.utc(2026, 12, 5, 12, 0),
            qualityLabel: quality?.label,
            qualityMultiplier: quality?.multiplier,
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ValuationScreen(valuationClient: client),
        ),
      );
      await tester.pumpAndSettle();

      // Quality selector IS shown because backend supplied quality options
      expect(find.text('Material Condition / Quality'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '2.5');
      await tester.ensureVisible(find.text('Calculate Value'));
      await tester.tap(find.text('Calculate Value'));
      await tester.pumpAndSettle();

      expect(find.text('Estimated Total Value'), findsOneWidget);
      expect(find.text('INR 1300.00'), findsOneWidget);
      expect(find.text('2.50 kg'), findsOneWidget);
      expect(find.text('INR 520.00 / kg'), findsOneWidget);
      expect(find.text('KabadiSetu Verified Rate Table'), findsOneWidget);
      expect(find.text('Last Updated'), findsOneWidget);
      expect(
        find.textContaining('Actual scrap rates vary by location'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Calculate Another Estimate'));
      await tester.tap(find.text('Calculate Another Estimate'));
      await tester.pumpAndSettle();

      expect(find.text('Estimated Total Value'), findsNothing);
    });

    testWidgets('No layout overflow on narrow mobile (320x568) and Chrome web (1280x800)',
        (WidgetTester tester) async {
      final client = _FakeValuationClient();
      final viewports = <String, Size>{
        'Narrow Mobile (320x568)': const Size(320, 568),
        'Chrome Desktop Web (1280x800)': const Size(1280, 800),
      };

      for (final entry in viewports.entries) {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;

        FlutterErrorDetails? capturedError;
        final originalOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          capturedError = details;
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ValuationScreen(
              key: ValueKey('viewport_${entry.key}'),
              valuationClient: client,
            ),
          ),
        );
        await tester.pumpAndSettle();

        FlutterError.onError = originalOnError;
        expect(
          capturedError,
          isNull,
          reason: 'Overflow on ${entry.key}: ${capturedError?.exceptionAsString()}',
        );
        expect(find.text('Estimate Scrap Value'), findsOneWidget);
        expect(find.text('Calculate Value'), findsOneWidget);

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });
  });
}
