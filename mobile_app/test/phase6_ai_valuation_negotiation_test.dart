import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/negotiation_models.dart';
import 'package:mobile_app/models/valuation_models.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/screens/negotiation/negotiation_screen.dart';
import 'package:mobile_app/screens/scan/scan_result_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/negotiation_service.dart';
import 'package:mobile_app/services/valuation_service.dart';
import 'package:mobile_app/services/waste_detection_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockConfirmClient implements VisionScanConfirmationClient {
  VisionScanConfirmRequest? lastRequest;
  String? lastScanId;

  @override
  Future<VisionScanConfirmationResult> confirmVisionScan({
    required String scanId,
    required VisionScanConfirmRequest request,
  }) async {
    lastScanId = scanId;
    lastRequest = request;
    return VisionScanConfirmationResult(
      id: scanId,
      primaryCategory: 'plastic',
      confirmedCategory: request.confirmedCategory,
      materialGrade: request.materialGrade,
      declaredQuality: request.declaredQuality,
      declaredWeightKg: request.declaredWeightKg,
      weightVerified: request.weightVerified,
      isManuallyCorrected: request.confirmedCategory != 'plastic',
      recognitionStatus: request.confirmedCategory != 'plastic'
          ? 'manually_corrected'
          : 'user_confirmed',
      correctionNotes: request.correctionNotes,
      confirmedAt: DateTime.utc(2026, 12, 20, 10, 0),
    );
  }
}

class _MockNegotiationClient implements NegotiationClient {
  NegotiationRecommendRequestModel? lastRequest;

  @override
  Future<NegotiationRecommendResponseModel> recommend(
    NegotiationRecommendRequestModel request,
  ) async {
    lastRequest = request;
    return const NegotiationRecommendResponseModel(
      advisoryOnly: true,
      materialCategory: 'plastic',
      quantityKg: 50.0,
      grade: 'Clear PET',
      quality: 'clean',
      bestNetOptionLabel: 'Auction Marketplace (After Transport)',
      bestEstimatedNetReturn: 1410.0,
      offerComparisons: [
        OfferNetComparison(
          optionId: 'quote-1',
          buyerName: 'Pune Local Kabadi',
          offerSource: 'buyer_quote',
          doorstepPickup: true,
          offeredRatePerKg: 24.0,
          quantityKg: 50.0,
          grossAmount: 1200.0,
          qualityDeduction: 0.0,
          transportAndExpenses: 20.0,
          estimatedNetReturn: 1180.0,
          netReturnPerKg: 23.60,
          differenceVsBest: -230.0,
          isBestOption: false,
        ),
        OfferNetComparison(
          optionId: 'benchmark',
          buyerName: 'Verified Recycler Benchmark',
          offerSource: 'verified_recycler_benchmark',
          doorstepPickup: false,
          offeredRatePerKg: 30.0,
          quantityKg: 50.0,
          grossAmount: 1500.0,
          qualityDeduction: 0.0,
          transportAndExpenses: 90.0,
          estimatedNetReturn: 1410.0,
          netReturnPerKg: 28.20,
          differenceVsBest: 0.0,
          isBestOption: true,
          isIndicativeOnly: true,
        ),
      ],
      channelComparisons: [
        ChannelNetReturn(
          channel: 'sell_individually',
          channelLabel: 'Sell Individually',
          eligible: true,
          rateUsedPerKg: 24.0,
          quantityKg: 50.0,
          grossAmount: 1200.0,
          qualityDeductions: 0.0,
          totalExpenses: 20.0,
          estimatedNetReturn: 1180.0,
          netReturnPerKg: 23.60,
          differenceVsBest: -230.0,
          isRecommended: false,
          explanation: 'Best individual offer nets INR 1180.00 after local transport.',
        ),
        ChannelNetReturn(
          channel: 'collective_pooling',
          channelLabel: 'Collective Pooling',
          eligible: true,
          rateUsedPerKg: 31.0,
          quantityKg: 50.0,
          grossAmount: 1550.0,
          qualityDeductions: 0.0,
          totalExpenses: 220.0,
          estimatedNetReturn: 1330.0,
          netReturnPerKg: 26.60,
          differenceVsBest: -80.0,
          isRecommended: false,
          explanation:
              'Bulk pooling gains +1.00/kg rate, minus INR 130.00 added pool transport/handling.',
        ),
        ChannelNetReturn(
          channel: 'auction_marketplace',
          channelLabel: 'Auction Marketplace',
          eligible: true,
          rateUsedPerKg: 30.0,
          quantityKg: 50.0,
          grossAmount: 1500.0,
          qualityDeductions: 0.0,
          totalExpenses: 90.0,
          estimatedNetReturn: 1410.0,
          netReturnPerKg: 28.20,
          differenceVsBest: 0.0,
          isRecommended: true,
          explanation:
              'Highest estimated net return (INR 1410.00) using transparent net calculation.',
        ),
      ],
      negotiation: NegotiationRangeModel(
        benchmarkRatePerKg: 30.0,
        benchmarkSource: 'Manual Indicative Input',
        benchmarkIsIndicative: true,
        breakEvenPerKg: 1.80,
        bestOfferedRatePerKg: 24.0,
        recommendedMinAcceptablePerKg: 26.40,
        recommendedTargetPerKg: 28.50,
        recommendedStretchPerKg: 30.0,
        acceptVsCounterImpactInr: 225.0,
        acceptVsRejectSummary:
            'Accepting 24.00/kg immediately nets INR 1180.00; countering near 28.50/kg adds +INR 225.00.',
        reasons: [
          'Break-even cost floor = INR 1.80/kg across 50.0 kg.',
          'Benchmark INR 30.00/kg is indicative manual input.',
        ],
      ),
      disclaimer:
          'Advisory estimate only. Decisions remain with the authorized user.',
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
  });

  group('Phase 6: Vision Confidence, Quality & Scan Confirmation', () {
    test('Parses Phase 6 confidence tier, classes, and disclaimer from JSON', () {
      final result = WasteDetectionResult.fromJson({
        'success': true,
        'model': 'best.pt',
        'model_classes': ['plastic', 'paper', 'glass', 'metal', 'ewaste', 'organic'],
        'detections': [
          {
            'class_id': 0,
            'class_name': 'plastic',
            'confidence': 0.48,
            'bbox': {'x1': 10, 'y1': 20, 'x2': 120, 'y2': 240},
          },
          {
            'class_id': 1,
            'class_name': 'paper',
            'confidence': 0.44,
            'bbox': {'x1': 140, 'y1': 30, 'x2': 240, 'y2': 200},
          },
        ],
        'detection_count': 2,
        'image_width': 640,
        'image_height': 480,
        'confidence_tier': 'low',
        'recognition_status': 'manual_confirmation_required',
        'requires_manual_confirmation': true,
        'quality_observation': 'Mixed categories detected visually.',
        'quantity_disclaimer':
            'Visual inference identifies objects only; physical weighing required.',
        'scan_id': 'scan-phase6-1',
      });

      expect(result.modelClasses.length, 6);
      expect(result.confidenceTier, 'low');
      expect(result.recognitionStatus, 'manual_confirmation_required');
      expect(result.requiresManualConfirmation, isTrue);
      expect(result.qualityObservation, contains('Mixed categories'));
      expect(result.quantityDisclaimer, contains('physical weighing'));
      expect(result.scanId, 'scan-phase6-1');
    });

    testWidgets('ScanResultScreen allows weight entry & persists manual correction',
        (WidgetTester tester) async {
      AuthService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response(
              jsonEncode({
                'access_token': 'jwt-collector',
                'refresh_token': 'ref-collector',
                'token_type': 'bearer',
                'expires_in': 1800,
                'user': {
                  'id': 'u1',
                  'full_name': 'Collector',
                  'email': 'collector@test.in',
                  'role': 'kabadiwala',
                  'is_active': true,
                  'is_verified': true,
                },
              }),
              200,
            )),
      );
      await AuthService.instance.signIn(
        emailOrPhone: 'collector@test.in',
        password: 'Password123!',
      );
      final confirmClient = _MockConfirmClient();

      final result = WasteDetectionResult(
        detectedMaterial: 'Plastic',
        categoryId: 'plastic',
        categoryName: 'Plastic',
        confidence: 0.46,
        detections: const [
          DetectedWasteObject(classId: 0, className: 'plastic', confidence: 0.46),
        ],
        modelVersion: 'best.pt',
        modelClasses: const ['plastic', 'paper', 'glass', 'metal', 'ewaste', 'organic'],
        confidenceTier: 'low',
        recognitionStatus: 'manual_confirmation_required',
        requiresManualConfirmation: true,
        qualityObservation: 'Low confidence or overlapping categories detected.',
        scanId: 'scan-99',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ScanResultScreen(
            result: result,
            confirmationClient: confirmClient,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Confidence Tier: LOW'),
        findsOneWidget,
      );
      expect(find.textContaining('best.pt'), findsOneWidget);

      await tester.ensureVisible(
        find.text('Verify Weight, Grade & Save Scan Confirmation'),
      );
      await tester.tap(find.text('Verify Weight, Grade & Save Scan Confirmation'));
      await tester.pumpAndSettle();

      // Switch to Paper using manual chips/text or keep edit flow and enter weight
      await tester.enterText(
        find.widgetWithText(TextField, 'Weight (kg, Optional)'),
        '12.5',
      );
      await tester.tap(find.text('Physically weighed on scale'));
      await tester.tap(find.text('Save Confirmation'));
      await tester.pumpAndSettle();

      expect(confirmClient.lastScanId, 'scan-99');
      expect(confirmClient.lastRequest?.declaredWeightKg, 12.5);
      expect(confirmClient.lastRequest?.weightVerified, isTrue);
      expect(find.textContaining('Confirmed Category:'), findsOneWidget);
      expect(find.text('Compare Offers & Net Return'), findsOneWidget);
    });
  });

  group('Phase 6: Valuation Decimal Net Return & Expired Rate Handling', () {
    test('Parses Decimal string fields and handles 422 missing/expired rate cleanly',
        () async {
      final estimate = ValuationEstimate.fromJson({
        'material_id': 'plastic',
        'material_name': 'Plastic',
        'quantity_kg': 20.0,
        'unit': 'kg',
        'grade': 'Clear PET',
        'rate_per_kg': 30.0,
        'estimated_total': 582.0,
        'currency': 'INR',
        'pricing_source': 'Manual Indicative Entry',
        'rate_type': 'manual_indicative',
        'is_indicative_manual': true,
        'gross_material_value': '600.00',
        'quality_adjustment': '60.00',
        'contamination_deduction': '33.00',
        'total_expenses': '45.00',
        'estimated_net_return': '582.00',
        'net_return_per_kg': '29.10',
        'break_even_selling_price': '45.00',
        'break_even_per_kg': '2.25',
      });

      expect(estimate.isIndicativeManual, isTrue);
      expect(estimate.grossMaterialValue, 600.0);
      expect(estimate.totalExpenses, 45.0);
      expect(estimate.estimatedNetReturn, 582.0);
      expect(estimate.breakEvenPerKg, 2.25);

      final service = ValuationService(
        baseUrl: 'http://127.0.0.1:8000',
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'detail':
                  'Active rate expired or unavailable. Provide manual_rate_per_kg for an indicative estimate.',
            }),
            422,
          ),
        ),
      );

      final resp = await service.calculateDetailedValuation(
        const ValuationCalculationRequest(
          material: ValuationMaterialOption(
            id: 'plastic',
            name: 'Plastic',
            categoryId: 'plastic',
            recyclable: true,
          ),
          quantityKg: 10.0,
        ),
      );
      expect(resp.isPricingUnavailable, isTrue);
      expect(resp.message, contains('manual_rate_per_kg'));
    });

    testWidgets('ValuationScreen calculates detailed Decimal valuation with manual rate',
        (WidgetTester tester) async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/valuation/rates')) {
          return http.Response(
            jsonEncode({
              'materials': [
                {
                  'id': 'plastic',
                  'name': 'Plastic',
                  'category_id': 'plastic',
                  'recyclable': true,
                  'rate_per_kg': null,
                  'expired_rate_hidden': true,
                  'quality_multipliers': [
                    {'id': 'clean', 'label': 'Clean & Dry', 'multiplier': 1.0},
                  ],
                },
              ],
              'has_pricing_configured': false,
              'message': 'No active market rates',
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'material_id': 'plastic',
            'material_name': 'Plastic',
            'quantity_kg': 20.0,
            'rate_per_kg': 25.0,
            'estimated_total': 450.0,
            'currency': 'INR',
            'pricing_source': 'Manual Indicative Entry',
            'is_indicative_manual': true,
            'gross_material_value': '500.00',
            'quality_adjustment': '0.00',
            'contamination_deduction': '0.00',
            'total_expenses': '50.00',
            'estimated_net_return': '450.00',
            'net_return_per_kg': '22.50',
            'break_even_selling_price': '50.00',
            'break_even_per_kg': '2.50',
          }),
          200,
        );
      });

      final service = ValuationService(
        baseUrl: 'http://127.0.0.1:8000',
        httpClient: mockHttp,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ValuationScreen(valuationClient: service),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '20');
      await tester.ensureVisible(
        find.text('Expenses, Contamination & Indicative Rate (Optional)'),
      );
      await tester.tap(
        find.text('Expenses, Contamination & Indicative Rate (Optional)'),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Transport (INR)'),
        '50',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Manual Rate (INR/kg)'),
        '25',
      );

      await tester.ensureVisible(find.text('Calculate Value'));
      await tester.tap(find.text('Calculate Value'));
      await tester.pumpAndSettle();

      expect(find.textContaining('INDICATIVE MANUAL RATE'), findsOneWidget);
      expect(find.text('INR 450.00'), findsWidgets);
      expect(find.text('Break-Even Selling Price'), findsOneWidget);
      expect(
        find.text('Compare Offers & Net Return (Smart Negotiation)'),
        findsOneWidget,
      );
    });
  });

  group('Phase 6: Smart Negotiation & 3-Channel Net-Return Responsive UI', () {
    for (final width in [390.0, 1440.0]) {
      testWidgets(
          'NegotiationScreen renders analysis cleanly without overflow at ${width.toInt()}px',
          (WidgetTester tester) async {
        tester.view.physicalSize = Size(width, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final client = _MockNegotiationClient();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: NegotiationScreen(
              initialCategory: 'plastic',
              initialQuantityKg: 50.0,
              initialGrade: 'Clear PET',
              client: client,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Add Quote'));
        await tester.tap(find.text('Add Quote'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Buyer / Mandi Name'),
          'Pune Local Kabadi',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Offered Rate (INR / kg)'),
          '24.0',
        );
        await tester.tap(find.text('Add Offer'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Analyze Offers & Net Return'));
        await tester.tap(find.text('Analyze Offers & Net Return'));
        await tester.pumpAndSettle();

        expect(client.lastRequest?.customOffers.length, 1);
        expect(find.text('ADVISORY ONLY — YOU DECIDE'), findsOneWidget);
        expect(find.text('INDICATIVE MANUAL BENCHMARK'), findsOneWidget);
        expect(find.text('Break-Even Floor'), findsOneWidget);
        expect(find.text('Target Counteroffer'), findsOneWidget);
        expect(find.text('3-Channel Net-Return Comparison'), findsOneWidget);
        expect(find.text('Sell Individually'), findsWidgets);
        expect(find.text('Collective Pooling'), findsWidgets);
        expect(find.text('Auction Marketplace'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
