import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/constants/app_constants.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/valuation_models.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/providers/valuation_controller.dart';
import 'package:mobile_app/screens/admin/admin_dashboard_screen.dart';
import 'package:mobile_app/screens/kabadi_ai/kabadi_ai_screen.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/valuation_service.dart';
import 'package:mobile_app/services/waste_detection_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
  });

  testWidgets(
      'KabadiAIScreen switches between EN, Hindi and Marathi and renders citations',
      (tester) async {
    final requestedLangs = <String>[];
    final mockClient = MockClient((request) async {
      const jsonUtf8Headers = {'content-type': 'application/json; charset=utf-8'};
      if (request.url.path == '/api/v1/kabadi-ai/status') {
        return http.Response(
          jsonEncode({
            'module': 'Kabadi AI & Document Retrieval',
            'status': 'ready',
            'mode': 'live_llm_rag',
            'llm_configured': true,
          }),
          200,
          headers: jsonUtf8Headers,
        );
      }
      if (request.url.path == '/api/v1/kabadi-ai/ask') {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final lang = payload['language'] as String? ?? 'en';
        requestedLangs.add(lang);
        return http.Response(
          jsonEncode({
            'answer': lang == 'mr'
                ? 'मराठी उत्तर: प्लास्टिक स्वच्छ धुवा.'
                : 'हिन्दी उत्तर: प्लास्टिक धोकर सूखा रखें।',
            'mode': 'live_llm_rag',
            'llm_configured': true,
            'language': lang,
            'citations': [
              {
                'source': 'kabadisetu/guide/$lang/plastic',
                'title': 'Plastic Guide ($lang)',
                'excerpt': 'Clean and dry.',
              }
            ],
          }),
          200,
          headers: jsonUtf8Headers,
        );
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: KabadiAIScreen(httpClient: mockClient),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Live OpenAI LLM + Document Retrieval active.'),
      findsOneWidget,
    );

    // Switch to Hindi and tap a localized quick prompt
    await tester.tap(find.widgetWithText(ChoiceChip, 'हिन्दी'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('प्लास्टिक की बोतलें कैसे तैयार करें?'));
    await tester.pumpAndSettle();

    expect(requestedLangs.contains('hi'), isTrue);
    expect(find.textContaining('हिन्दी उत्तर'), findsOneWidget);
    expect(find.textContaining('Plastic Guide (hi)'), findsOneWidget);

    // Switch to Marathi and tap a localized quick prompt
    await tester.tap(find.widgetWithText(ChoiceChip, 'मराठी'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('प्लास्टिक बाटल्या कशा तयार कराव्यात?'));
    await tester.pumpAndSettle();

    expect(requestedLangs.contains('mr'), isTrue);
    expect(find.textContaining('मराठी उत्तर'), findsOneWidget);
  });

  testWidgets('WasteListingsScreen supports Kabadiwala category and search filtering',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode({
              'access_token': 'jwt-kabadi',
              'refresh_token': 'ref-kabadi',
              'token_type': 'bearer',
              'expires_in': 1800,
              'user': {
                'id': 'kab-1',
                'full_name': 'Kabadi Partner',
                'email': 'kab@kabadisetu.in',
                'role': 'kabadiwala',
                'is_active': true,
                'is_verified': true,
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              },
            }),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'kab@kabadisetu.in',
      password: 'Password123!',
    );

    ListingService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/listings') {
          return http.Response(
            jsonEncode([
              {
                'id': 'lst-p',
                'household_id': 'hh-1',
                'title': 'Clean PET Bottles',
                'category': 'Plastic',
                'estimated_weight_kg': 4.5,
                'condition': 'clean',
                'city': 'Pune',
                'area': 'Kothrud',
                'status': 'open',
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              },
              {
                'id': 'lst-m',
                'household_id': 'hh-2',
                'title': 'Copper Coil Bundle',
                'category': 'Metal',
                'estimated_weight_kg': 3.0,
                'condition': 'clean',
                'city': 'Mumbai',
                'area': 'Dadar',
                'status': 'open',
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              },
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/valuation/rates') {
          return http.Response(jsonEncode({'materials': []}), 200);
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const WasteListingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Clean PET Bottles'), findsOneWidget);
    expect(find.text('Copper Coil Bundle'), findsOneWidget);

    // Filter by Metal category chip
    await tester.tap(find.widgetWithText(ChoiceChip, 'Metal'));
    await tester.pumpAndSettle();

    expect(find.text('Clean PET Bottles'), findsNothing);
    expect(find.text('Copper Coil Bundle'), findsOneWidget);

    // Search by city that matches nothing under Metal
    await tester.enterText(find.byType(TextField), 'Pune');
    await tester.pumpAndSettle();
    expect(find.text('No listings match current filters.'), findsOneWidget);
  });

  test('All core services share normalized AppConstants API base URL', () {
    final valuation = ValuationService();
    final detection = WasteDetectionService();

    expect(AppConstants.effectiveApiBaseUrl, 'http://127.0.0.1:8001');
    expect(AuthService.instance.baseUrl, AppConstants.effectiveApiBaseUrl);
    expect(EcosystemService.instance.baseUrl, AppConstants.effectiveApiBaseUrl);
    expect(ListingService.instance.baseUrl, AppConstants.effectiveApiBaseUrl);
    expect(valuation.baseUrl, AppConstants.effectiveApiBaseUrl);
    expect(detection.baseUrl, AppConstants.effectiveApiBaseUrl);

    expect(
      AppConstants.apiV1Uri(
        '/auth/register',
        baseUrl: 'https://api.kabadisetu.in///',
      ).toString(),
      'https://api.kabadisetu.in/api/v1/auth/register',
    );
    expect(
      AppConstants.apiV1Uri('/kabadi-ai/ask').toString(),
      '${AppConstants.effectiveApiBaseUrl}/api/v1/kabadi-ai/ask',
    );
  });

  testWidgets('KabadiAIScreen voice input captures speech and TTS speaks reply',
      (tester) async {
    String? spokenText;
    String? spokenLocale;
    final mockClient = MockClient((request) async {
      const headers = {'content-type': 'application/json; charset=utf-8'};
      if (request.url.path == '/api/v1/kabadi-ai/status') {
        return http.Response(
          jsonEncode({'status': 'ready', 'llm_configured': true}),
          200,
          headers: headers,
        );
      }
      if (request.url.path == '/api/v1/kabadi-ai/ask') {
        return http.Response(
          jsonEncode({
            'answer': 'Clean plastic bottles before collection.',
            'llm_configured': true,
            'language': 'en',
            'citations': const [],
          }),
          200,
          headers: headers,
        );
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: KabadiAIScreen(
          httpClient: mockClient,
          onVoiceCapture: (locale) async => 'How to clean plastic bottles?',
          onSpeakReply: (text, locale) async {
            spokenText = text;
            spokenLocale = locale;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Toggle auto-TTS on and trigger voice input
    await tester.tap(find.byIcon(Icons.volume_off_outlined));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.mic_none_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Clean plastic bottles before collection.'), findsOneWidget);
    expect(spokenText, 'Clean plastic bottles before collection.');
    expect(spokenLocale, 'en-IN');
  });

  testWidgets('Kabadiwala withdraws pending offer from My Offers sheet',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode({
              'access_token': 'jwt-kabadi',
              'refresh_token': 'ref-kabadi',
              'token_type': 'bearer',
              'expires_in': 1800,
              'user': {
                'id': 'kab-1',
                'full_name': 'Kabadi Partner',
                'email': 'kab@kabadisetu.in',
                'role': 'kabadiwala',
                'is_active': true,
                'is_verified': true,
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              },
            }),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'kab@kabadisetu.in',
      password: 'Password123!',
    );

    ListingService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response('[]', 200)),
    );
    String? withdrawnId;
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/offers' && request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'off-wd-1',
                'listing_id': 'lst-1',
                'kabadiwala_id': 'kab-1',
                'listing_title': 'PET Bale',
                'offered_rate_per_kg': 22.0,
                'estimated_total_inr': 88.0,
                'status': 'pending',
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/offers/off-wd-1/withdraw') {
          withdrawnId = 'off-wd-1';
          return http.Response(
            jsonEncode({
              'id': 'off-wd-1',
              'listing_id': 'lst-1',
              'kabadiwala_id': 'kab-1',
              'listing_title': 'PET Bale',
              'offered_rate_per_kg': 22.0,
              'estimated_total_inr': 88.0,
              'status': 'withdrawn',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/valuation/rates') {
          return http.Response(jsonEncode({'materials': []}), 200);
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const WasteListingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('My Offers'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();

    expect(withdrawnId, 'off-wd-1');
    expect(find.textContaining('Status: withdrawn'), findsOneWidget);
  });

  testWidgets('AdminDashboardScreen displays Pickups and Audit Logs tabs',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode({
              'access_token': 'jwt-admin',
              'refresh_token': 'ref-admin',
              'token_type': 'bearer',
              'expires_in': 1800,
              'user': {
                'id': 'adm-1',
                'full_name': 'Platform Admin',
                'email': 'admin@kabadisetu.in',
                'role': 'admin',
                'is_active': true,
                'is_verified': true,
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              },
            }),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'admin@kabadisetu.in',
      password: 'Password123!',
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/analytics/summary') {
          return http.Response(
            jsonEncode({
              'scope': 'ecosystem',
              'total_listings': 1,
              'open_listings': 1,
              'completed_pickups': 1,
              'total_verified_weight_kg': 4.5,
              'total_transaction_amount_inr': 117.0,
              'estimated_co2_saved_kg': 2.9,
              'co2_factor_kg_per_kg': 0.65,
              'co2_methodology_note': 'Test',
              'verified_recyclers_count': 1,
              'total_recycler_batches': 1,
              'total_scrap_dna_passports': 1,
              'material_breakdown': {},
              'recent_activities': [],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/pickups') {
          return http.Response(
            jsonEncode([
              {
                'id': 'p-1',
                'listing_id': 'lst-1',
                'household_id': 'hh-1',
                'listing_title': 'Audit PET Pickup',
                'status': 'completed',
                'actual_weight_kg': 4.5,
                'total_payout_inr': 117.0,
                'status_history': [],
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/admin/audit-logs') {
          return http.Response(
            jsonEncode([
              {
                'id': 'log-1',
                'action': 'recycler.verified',
                'resource_type': 'recycler_profile',
                'resource_id': 'rp-1',
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/valuation/rates') {
          return http.Response(jsonEncode({'materials': []}), 200);
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const AdminDashboardScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Pickups'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pickups'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Audit PET Pickup'), findsOneWidget);

    await tester.ensureVisible(find.text('Audit Logs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audit Logs'));
    await tester.pumpAndSettle();
    expect(find.text('recycler.verified'), findsOneWidget);
  });

  testWidgets('Authenticated ValuationScreen hides demo fallback button when rates unavailable',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode({
              'access_token': 'jwt-hh',
              'refresh_token': 'ref-hh',
              'token_type': 'bearer',
              'expires_in': 1800,
              'user': {
                'id': 'hh-val',
                'full_name': 'Authenticated Household',
                'email': 'hhval@kabadisetu.in',
                'role': 'household',
                'is_active': true,
                'is_verified': true,
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              },
            }),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'hhval@kabadisetu.in',
      password: 'Password123!',
    );

    final offlineClient = _AuthUnavailableValuationClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ValuationScreen(
          controller: ValuationController(client: offlineClient),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '4');
    await tester.ensureVisible(find.text('Calculate Value'));
    await tester.tap(find.text('Calculate Value'));
    await tester.pumpAndSettle();

    expect(find.text('Backend Pricing Currently Unavailable'), findsOneWidget);
    expect(
      find.text('Estimate with Sample Reference Rates (Demo)'),
      findsNothing,
    );
  });
}

class _AuthUnavailableValuationClient implements ValuationClient {
  @override
  String get baseUrl => AppConstants.effectiveApiBaseUrl;

  @override
  Future<ValuationCatalogResponse> fetchMaterialsAndRates() async {
    return ValuationCatalogResponse(
      materials: WasteCategoryInfo.supportedCategories
          .map(ValuationMaterialOption.fromCategory)
          .toList(),
      hasPricingConfigured: false,
      message: 'Unconfigured',
      endpointUrl: '$baseUrl/api/v1/valuation/rates',
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  }) async {
    return ValuationCalculationResponse(
      status: ValuationResponseStatus.pricingUnavailable,
      message: 'Admin must publish live rate.',
      endpointUrl: '$baseUrl/api/v1/valuation/calculate',
    );
  }
}
