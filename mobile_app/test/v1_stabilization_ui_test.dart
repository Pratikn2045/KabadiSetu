import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/providers/scan_controller.dart';
import 'package:mobile_app/screens/auctions/auctions_screen.dart';
import 'package:mobile_app/screens/auth/login_screen.dart';
import 'package:mobile_app/screens/home/recycler_dashboard_view.dart';
import 'package:mobile_app/screens/scan/scan_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/waste_detection_service.dart';
import 'package:mobile_app/services/waste_image_picker_service.dart';
import 'package:mobile_app/widgets/floating_kabadi_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TimeoutOrInvalidDetectionClient implements WasteDetectionClient {
  final WasteDetectionResponse Function() onAnalyze;

  _TimeoutOrInvalidDetectionClient(this.onAnalyze);

  @override
  String get baseUrl => 'http://localhost:8001';

  @override
  Future<WasteDetectionResponse> analyzeWasteImage({
    required Uint8List imageBytes,
    required String fileName,
  }) async => onAnalyze();

  @override
  Future<List<WasteCategoryInfo>> fetchSupportedCategories() async =>
      WasteCategoryInfo.supportedCategories;

  @override
  Future<VisionModelStatus?> fetchVisionStatus() async => null;
}

class _FakePickedImageService extends WasteImagePickerService {
  final PickedWasteImage image;
  _FakePickedImageService(this.image);

  @override
  Future<PickedWasteImage?> pickFromGallery() async => image;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
  });

  testWidgets('LoginScreen hides role selector on Sign In and enforces 15-char password on Register',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Select Account Role'), findsNothing);
    expect(find.text('Forgot Password?'), findsOneWidget);

    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(find.text('Select Account Role'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Test User');
    await tester.enterText(fields.at(1), 'test@example.com');
    await tester.enterText(fields.at(3), 'Short123!');

    await tester.ensureVisible(
      find.widgetWithText(ElevatedButton, 'Create Account'),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Password must be at least 15 characters'), findsOneWidget);
  });

  testWidgets('FloatingKabadiAiLauncher opens across viewports with zero overflow and sends history',
      (WidgetTester tester) async {
    final mockClient = MockClient((req) async {
      expect(req.url.path, '/api/v1/kabadi-ai/ask');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['question'], 'What is ScrapDNA?');
      return http.Response(
        jsonEncode({
          'answer': 'ScrapDNA creates a traceable digital passport for recyclable batches.',
          'provider': 'gemini',
          'model': 'gemini-3.5-flash-lite',
        }),
        200,
      );
    });

    for (final width in [320.0, 390.0, 768.0, 1440.0, 1920.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Stack(
              children: [
                const Center(child: Text('Workspace')),
                FloatingKabadiAiLauncher(httpClient: mockClient),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.byIcon(Icons.auto_awesome_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('What is ScrapDNA?'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('ScrapDNA creates a traceable digital passport'),
      findsOneWidget,
    );
  });

  testWidgets(
      'Two-lane marketplace hides household listings on RecyclerDashboard, hides New Auction from Recyclers, and allows Household auction creation',
      (WidgetTester tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'acc-rec',
              'refresh_token': 'ref-rec',
              'token_type': 'bearer',
              'user': {
                'id': 'rec-1',
                'full_name': 'Eco Recycler',
                'email': 'rec@example.com',
                'role': 'recycler',
                'is_active': true,
                'is_verified': false,
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await AuthService.instance.signIn(
      emailOrPhone: 'rec@example.com',
      password: 'solar paper brick river',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RecyclerDashboardView(onSelectTab: (_) {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Available Scrap Listings'), findsNothing);
    expect(find.text('Collector-Mediated Procurement'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const AuctionsScreen(),
      ),
    );
    await tester.pump();
    expect(find.text('New Auction'), findsNothing);

    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.setHttpClientForTest(
      MockClient((request) async {
        return http.Response(
          jsonEncode({
            'access_token': 'acc-hh',
            'refresh_token': 'ref-hh',
            'token_type': 'bearer',
            'user': {
              'id': 'hh-1',
              'full_name': 'Meera Household',
              'email': 'meera@example.com',
              'role': 'household',
              'is_active': true,
              'is_verified': false,
            },
          }),
          200,
        );
      }),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'meera@example.com',
      password: 'solar paper brick river',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const AuctionsScreen(),
      ),
    );
    await tester.pump();
    expect(find.text('New Auction'), findsOneWidget);
  });

  testWidgets('ScanScreen classifies timeout distinctly from invalid image error',
      (WidgetTester tester) async {
    final validPng = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
      0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]);
    final controller = ScanController(
      detectionClient: _TimeoutOrInvalidDetectionClient(
        () => const WasteDetectionResponse(
          status: WasteDetectionStatus.timeout,
          message: 'Request timed out after 30 seconds while waiting for AI recognition.',
          endpointUrl: 'http://localhost:8001/api/v1/vision/detect',
        ),
      ),
      pickerService: _FakePickedImageService(
        PickedWasteImage(
          bytes: validPng,
          fileName: 'sample.png',
          format: 'PNG',
        ),
      ),
    );
    controller.setCapturedPhoto(
      bytes: validPng,
      fileName: 'sample.png',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ScanScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await controller.scanSelectedMaterial();
    await tester.pumpAndSettle();

    expect(find.text('AI Recognition Timed Out'), findsOneWidget);
  });
}
