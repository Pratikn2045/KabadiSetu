import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/valuation_models.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/scan/scan_result_screen.dart';
import 'package:mobile_app/screens/scan/scan_screen.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/valuation_service.dart';
import 'package:mobile_app/services/waste_detection_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _validPng = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

class _MemoryXFile extends XFile {
  final Uint8List _bytes;
  final String _name;

  _MemoryXFile(this._bytes, this._name)
    : super.fromData(_bytes, name: _name, mimeType: 'image/png');

  @override
  String get name => _name;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;
}

class _FakePicker extends ImagePicker {
  final XFile? file;
  _FakePicker(this.file);

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => file;
}

class _WorkflowDetectionClient implements WasteDetectionClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8001';

  final Future<WasteDetectionResponse> Function() onDetect;

  _WorkflowDetectionClient(this.onDetect);

  @override
  Future<VisionModelStatus?> fetchVisionStatus() async =>
      const VisionModelStatus(
        configured: true,
        weightsPresent: true,
        runtimeAvailable: true,
        modelPath: 'ai_vision/models/best.pt',
        modelName: 'best.pt',
        expectedClasses: ['plastic', 'paper'],
        message: 'Ready',
      );

  @override
  Future<WasteDetectionResponse> analyzeWasteImage({
    required Uint8List imageBytes,
    required String fileName,
  }) => onDetect();

  @override
  Future<List<WasteCategoryInfo>> fetchSupportedCategories() async =>
      WasteCategoryInfo.supportedCategories;
}

class _WorkflowValuationClient implements ValuationClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8001';

  @override
  Future<ValuationCatalogResponse> fetchMaterialsAndRates() async {
    return ValuationCatalogResponse(
      materials: [
        ValuationMaterialOption(
          id: 'plastic',
          name: 'Plastic',
          categoryId: 'plastic',
          recyclable: true,
          ratePerKg: 24.0,
          currency: 'INR',
          pricingSource: 'Verified Household Rate',
          lastUpdated: DateTime.utc(2026, 12, 22, 10, 0),
          qualityOptions: const [
            QualityConditionOption(
              id: 'clean',
              label: 'Clean & Sorted',
              multiplier: 1.0,
            ),
            QualityConditionOption(
              id: 'mixed',
              label: 'Mixed',
              multiplier: 0.85,
            ),
          ],
        ),
      ],
      hasPricingConfigured: true,
      message: 'Active rates loaded',
      endpointUrl: 'http://127.0.0.1:8001/api/v1/valuation/rates',
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  }) async {
    final mult = quality?.multiplier ?? 1.0;
    return ValuationCalculationResponse(
      status: ValuationResponseStatus.success,
      message: 'OK',
      endpointUrl: 'http://127.0.0.1:8001/api/v1/valuation/calculate',
      estimate: ValuationEstimate(
        materialName: material.name,
        quantityKg: quantityKg,
        ratePerKg: material.ratePerKg ?? 24.0,
        estimatedTotal: ValuationEstimate.computeTotal(
          quantityKg: quantityKg,
          ratePerKg: material.ratePerKg ?? 24.0,
          qualityMultiplier: mult,
        ),
        currency: 'INR',
        pricingSource: 'Verified Household Rate',
        qualityLabel: quality?.label,
        qualityMultiplier: mult,
      ),
    );
  }
}

Future<void> _signInHousehold() async {
  SharedPreferences.setMockInitialValues({});
  await AuthService.instance.signOut(notifyServer: false);
  AuthService.instance.setHttpClientForTest(
    MockClient(
      (_) async => http.Response(
        jsonEncode({
          'access_token': 'jwt-hh-chunk2',
          'refresh_token': 'ref-hh-chunk2',
          'user': {
            'id': 'hh-chunk2',
            'full_name': 'Asha Household',
            'email': 'asha@kabadisetu.in',
            'role': 'household',
            'city': 'Pune',
            'area': 'Kothrud',
            'is_active': true,
            'is_verified': true,
          },
        }),
        200,
      ),
    ),
  );
  await AuthService.instance.signIn(
    emailOrPhone: 'asha@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
  });

  group('Household Chunk 2: Waste-to-Value Workflow Tests', () {
    testWidgets(
      'Uncertain low-confidence AI prediction requires explicit confirmation before unlocking valuation & listing',
      (WidgetTester tester) async {
        const uncertain = WasteDetectionResult(
          detectedMaterial: 'Plastic',
          categoryId: 'plastic',
          categoryName: 'Plastic',
          confidence: 0.52,
          modelVersion: 'best.pt',
          confidenceTier: 'low',
          recognitionStatus: 'manual_confirmation_required',
          requiresManualConfirmation: true,
          scanId: 'scan-uncertain-1',
          detections: [
            DetectedWasteObject(
              classId: 0,
              className: 'plastic',
              confidence: 0.52,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const ScanResultScreen(result: uncertain),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Confirm or Correct Uncertain Material'),
          findsOneWidget,
        );
        expect(find.text('Confirm Material & Estimate Value'), findsNothing);
        expect(find.text('Post Scrap from Scan'), findsNothing);

        await tester.ensureVisible(find.text('Confirm Plastic Suggestion'));
        await tester.tap(find.text('Confirm Plastic Suggestion'));
        await tester.pumpAndSettle();

        expect(find.text('Confirm Material & Estimate Value'), findsOneWidget);
        expect(find.text('Post Scrap from Scan'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scan upload shows progress, handles network failure & retry cleanly, then opens ScanResultScreen',
      (WidgetTester tester) async {
        int calls = 0;
        final secondCompleter = Completer<WasteDetectionResponse>();
        final client = _WorkflowDetectionClient(() {
          calls++;
          if (calls == 1) {
            return Future.value(
              const WasteDetectionResponse(
                status: WasteDetectionStatus.backendUnavailable,
                message: 'Connection refused',
                endpointUrl: 'http://127.0.0.1:8001/api/v1/vision/detect',
              ),
            );
          }
          return secondCompleter.future;
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ScanScreen(
              detectionClient: client,
              imagePicker: _FakePicker(_MemoryXFile(_validPng, 'pet.png')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Select Image from Gallery'));
        await tester.tap(find.text('Select Image from Gallery'));
        await tester.pumpAndSettle();

        expect(find.text('pet.png'), findsOneWidget);
        await tester.ensureVisible(find.text('Analyze Material'));
        await tester.tap(find.text('Analyze Material'));
        await tester.pumpAndSettle();

        expect(
          find.text('AI Recognition Currently Unavailable'),
          findsOneWidget,
        );

        // Retry scan -> verifies uploading progress indicator & filename feedback
        await tester.ensureVisible(find.text('Retry Scan'));
        await tester.tap(find.text('Retry Scan'));
        await tester.pump();

        expect(find.text('Analyzing Material...'), findsOneWidget);
        expect(find.textContaining('Uploading pet.png'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        secondCompleter.complete(
          const WasteDetectionResponse(
            status: WasteDetectionStatus.success,
            message: 'Detected 1 item',
            endpointUrl: 'http://127.0.0.1:8001/api/v1/vision/detect',
            result: WasteDetectionResult(
              detectedMaterial: 'Plastic',
              categoryId: 'plastic',
              categoryName: 'Plastic',
              confidence: 0.92,
              confidenceTier: 'high',
              recognitionStatus: 'ai_suggested',
              requiresManualConfirmation: false,
              scanId: 'scan-retry-ok',
              detections: [
                DetectedWasteObject(
                  classId: 0,
                  className: 'plastic',
                  confidence: 0.92,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ScanResultScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Valuation shows condition range & weighing disclaimer, connects to WasteListings -> Pickup -> ScrapDNA with duplicate prevention',
      (WidgetTester tester) async {
        await _signInHousehold();

        int createListingCalls = 0;
        int requestPickupCalls = 0;
        final createdListings = <Map<String, dynamic>>[];
        final createdPickups = <Map<String, dynamic>>[];

        ListingService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.method == 'GET' && req.url.path.endsWith('/listings')) {
              return http.Response(jsonEncode(createdListings), 200);
            }
            if (req.method == 'POST' && req.url.path.endsWith('/listings')) {
              createListingCalls++;
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final created = {
                'id': 'lst-c2-$createListingCalls',
                'household_id': 'hh-chunk2',
                'title': body['title'],
                'category': body['category'],
                'estimated_weight_kg': body['estimated_weight_kg'],
                'condition': body['condition'] ?? 'clean',
                'status': body['status'] ?? 'open',
                'ai_scan_id': body['ai_scan_id'],
              };
              createdListings.add(created);
              return http.Response(jsonEncode(created), 201);
            }
            return http.Response('{}', 200);
          }),
        );

        final pickupCompleter = Completer<void>();
        EcosystemService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.method == 'GET' && req.url.path.endsWith('/pickups')) {
              return http.Response(jsonEncode(createdPickups), 200);
            }
            if (req.method == 'POST' && req.url.path.endsWith('/pickups')) {
              requestPickupCalls++;
              await pickupCompleter.future;
              final pk = {
                'id': 'pk-c2-1',
                'listing_id': 'lst-c2-1',
                'household_id': 'hh-chunk2',
                'listing_title': 'Plastic Bundle',
                'listing_category': 'Plastic',
                'status': 'requested',
              };
              createdPickups.add(pk);
              return http.Response(jsonEncode(pk), 201);
            }
            if (req.method == 'POST' &&
                req.url.path.endsWith('/scrap-dna/from-source')) {
              return http.Response(
                jsonEncode({
                  'id': 'pp-c2-1',
                  'passport_code': 'SDNA-CHUNK201',
                  'qr_payload': 'kabadisetu://scrapdna/SDNA-CHUNK201',
                  'material_category': 'Plastic',
                  'weight_kg': 6.0,
                  'current_stage': 'listed',
                  'verification_status': 'unverified',
                  'signature_valid': true,
                  'events': [],
                }),
                201,
              );
            }
            return http.Response('[]', 200);
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ValuationScreen(
              initialCategory: 'plastic',
              initialMaterial: 'Plastic',
              scanId: 'scan-flow-1',
              valuationClient: _WorkflowValuationClient(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).first, '6');
        await tester.ensureVisible(find.text('Calculate Value'));
        await tester.tap(find.text('Calculate Value'));
        await tester.pumpAndSettle();

        expect(find.text('Indicative Range (By Condition)'), findsOneWidget);
        expect(find.text('INR 122.40 – INR 144.00'), findsOneWidget);
        expect(
          find.textContaining('Estimate Only — Not Final Settlement'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Save & Post Scrap Listing'));
        await tester.tap(find.text('Save & Post Scrap Listing'));
        await tester.pumpAndSettle();

        expect(find.byType(WasteListingsScreen), findsOneWidget);
        expect(
          find.textContaining('Linked to verified AI Scan (scan-flow-1)'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Publish'));
        await tester.tap(find.text('Publish'));
        await tester.pumpAndSettle();

        expect(createListingCalls, 1);
        expect(find.text('Listing Published: Plastic Bundle'), findsOneWidget);

        // Request pickup twice while in flight -> duplicate blocked
        await tester.ensureVisible(find.text('Request Pickup Now'));
        await tester.tap(find.text('Request Pickup Now'));
        await tester.pump();
        expect(find.text('Requesting...'), findsWidgets);
        await tester.tap(find.text('Requesting...').first, warnIfMissed: false);
        await tester.pump();
        expect(requestPickupCalls, 1);

        pickupCompleter.complete();
        await tester.pumpAndSettle();

        expect(find.text('View Pickup Status'), findsOneWidget);
        expect(find.text('Track Pickup'), findsOneWidget);

        // Open ScrapDNA passport for created listing
        await tester.ensureVisible(find.text('ScrapDNA Passport'));
        await tester.tap(find.text('ScrapDNA Passport'));
        await tester.pumpAndSettle();
        expect(find.byType(ScrapDnaScreen), findsOneWidget);
        expect(find.text('SDNA-CHUNK201'), findsWidgets);

        Navigator.of(tester.element(find.byType(ScrapDnaScreen))).pop();
        await tester.pumpAndSettle();

        // Track Pickup opens PickupsScreen
        await tester.drag(find.byType(RefreshIndicator), const Offset(0, -250));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Track Pickup'));
        await tester.tap(find.text('Track Pickup'));
        await tester.pumpAndSettle();
        expect(find.byType(PickupsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WasteListingsScreen prevents duplicate create dialog when scan already has active listing',
      (WidgetTester tester) async {
        await _signInHousehold();
        ListingService.instance.setHttpClientForTest(
          MockClient(
            (_) async => http.Response(
              jsonEncode([
                {
                  'id': 'lst-existing',
                  'household_id': 'hh-chunk2',
                  'title': 'Plastic Bundle',
                  'category': 'Plastic',
                  'estimated_weight_kg': 4.0,
                  'status': 'open',
                  'ai_scan_id': 'scan-dup-1',
                },
              ]),
              200,
            ),
          ),
        );
        EcosystemService.instance.setHttpClientForTest(
          MockClient((_) async => http.Response('[]', 200)),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const WasteListingsScreen(
              prefillTitle: 'Plastic Bundle',
              prefillCategory: 'Plastic',
              prefillWeightKg: 4.0,
              prefillScanId: 'scan-dup-1',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('A listing is already active for this AI scan'),
          findsOneWidget,
        );
        expect(find.text('Post Recyclable Scrap Listing'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    for (final size in const [
      Size(390, 844),
      Size(768, 1024),
      Size(1440, 900),
    ]) {
      testWidgets(
        'Workflow screens render without overflow at ${size.width.toInt()}px',
        (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: ScanScreen(
                detectionClient: _WorkflowDetectionClient(
                  () async => const WasteDetectionResponse(
                    status: WasteDetectionStatus.error,
                    message: 'err',
                    endpointUrl: 'http://127.0.0.1:8001/api/v1/vision/detect',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ScanScreen), findsOneWidget);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ScanResultScreen(
                result: WasteDetectionResult(
                  detectedMaterial: 'Plastic',
                  categoryId: 'plastic',
                  categoryName: 'Plastic',
                  confidence: 0.45,
                  confidenceTier: 'low',
                  recognitionStatus: 'manual_confirmation_required',
                  requiresManualConfirmation: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ScanResultScreen), findsOneWidget);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: ValuationScreen(
                initialCategory: 'plastic',
                valuationClient: _WorkflowValuationClient(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ValuationScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
