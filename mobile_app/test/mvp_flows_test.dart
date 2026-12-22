import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/valuation_models.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/screens/auth/login_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/kabadi_ai/kabadi_ai_screen.dart';
import 'package:mobile_app/screens/profile/profile_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/valuation_service.dart';

class _OfflineValuationClient implements ValuationClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8000';

  @override
  Future<ValuationCatalogResponse> fetchMaterialsAndRates() async {
    return ValuationCatalogResponse(
      materials: WasteCategoryInfo.supportedCategories
          .map(ValuationMaterialOption.fromCategory)
          .toList(),
      hasPricingConfigured: false,
      message: 'Offline',
      endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/rates',
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  }) async {
    return const ValuationCalculationResponse(
      status: ValuationResponseStatus.pricingUnavailable,
      message: 'Backend pricing endpoint not configured yet.',
      endpointUrl: 'http://127.0.0.1:8000/api/v1/valuation/calculate',
    );
  }
}

void main() {
  group('MVP Demo Readiness: RecyclersScreen Tests', () {
    testWidgets('Filters sample recyclers, searches, and logs demo pickup request',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RecyclersScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verified Recyclers'), findsOneWidget);
      expect(
        find.textContaining('Sample Recycler Directory (Demo Data)'),
        findsOneWidget,
      );
      expect(find.text('GreenCycle Scrap Hub'), findsOneWidget);
      expect(find.text('Swachh E-Waste & Metals'), findsOneWidget);

      // Filter by E-Waste
      await tester.tap(find.widgetWithText(ChoiceChip, 'E-Waste'));
      await tester.pumpAndSettle();

      expect(find.text('GreenCycle Scrap Hub'), findsNothing);
      expect(find.text('Swachh E-Waste & Metals'), findsOneWidget);

      // Request demo pickup
      await tester.ensureVisible(find.text('Request Pickup (Demo)').first);
      await tester.tap(find.text('Request Pickup (Demo)').first);
      await tester.pumpAndSettle();

      expect(find.text('Pickup Requested (Demo)'), findsOneWidget);
      expect(
        find.textContaining('Demo pickup request logged'),
        findsOneWidget,
      );
    });
  });

  group('MVP Demo Readiness: KabadiAIScreen Tests', () {
    testWidgets('Handles quick prompt and custom question with built-in recycling guide',
        (WidgetTester tester) async {
      final mockHttp = MockClient((request) async {
        return http.Response(
          jsonEncode({'module': 'Kabadi AI', 'status': 'ready'}),
          200,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: KabadiAIScreen(httpClient: mockHttp),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kabadi AI Advisor'), findsOneWidget);
      expect(
        find.textContaining('Curated Recycling Guide (OpenAI LLM chat pending)'),
        findsOneWidget,
      );

      // Tap quick prompt chip
      await tester.tap(find.text('How to prepare plastic bottles?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Plastic Prep Guide:'), findsOneWidget);

      // Enter custom question
      await tester.enterText(
        find.byType(TextField),
        'Can I recycle copper wire?',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('Scrap Metals Guide:'), findsOneWidget);
    });
  });

  group('MVP Demo Readiness: Valuation Sample Reference Fallback Test', () {
    testWidgets(
        'Explicit Sample Reference Rates preview marks calculation clearly as demo',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ValuationScreen(valuationClient: _OfflineValuationClient()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '5');
      await tester.ensureVisible(find.text('Calculate Value'));
      await tester.tap(find.text('Calculate Value'));
      await tester.pumpAndSettle();

      expect(find.text('Backend Pricing Currently Unavailable'), findsOneWidget);
      expect(
        find.text('Estimate with Sample Reference Rates (Demo)'),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.text('Estimate with Sample Reference Rates (Demo)'),
      );
      await tester.tap(
        find.text('Estimate with Sample Reference Rates (Demo)'),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('SAMPLE DEMO ESTIMATE'), findsOneWidget);
      expect(find.text('INR 90.00'), findsOneWidget); // 5 kg * INR 18/kg plastic
    });
  });

  group('Presentation Readiness: Responsive Chrome & Mobile Layout Tests', () {
    testWidgets(
        'Login, Home, Recyclers, Kabadi AI, and Profile render with zero overflow on narrow mobile (320x568) and Chrome desktop (1280x800)',
        (WidgetTester tester) async {
      final offlineHttp = MockClient((_) async => http.Response('{}', 503));
      final viewports = <String, Size>{
        'Narrow Mobile (320x568)': const Size(320, 568),
        'Chrome Desktop (1280x800)': const Size(1280, 800),
      };

      for (final entry in viewports.entries) {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;

        final screens = <Widget>[
          const LoginScreen(),
          const HomeScreen(),
          const RecyclersScreen(),
          KabadiAIScreen(httpClient: offlineHttp),
          const ProfileScreen(),
        ];

        for (final screen in screens) {
          FlutterErrorDetails? capturedError;
          final originalOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            capturedError = details;
          };
          try {
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.lightTheme,
                home: screen,
              ),
            );
            await tester.pumpAndSettle();
          } finally {
            FlutterError.onError = originalOnError;
          }

          expect(
            capturedError,
            isNull,
            reason:
                'Overflow on ${entry.key} for ${screen.runtimeType}: ${capturedError?.exceptionAsString()}',
          );
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });
  });
}
