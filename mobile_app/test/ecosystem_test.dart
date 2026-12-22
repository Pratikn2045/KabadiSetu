import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _authPayload({String role = 'kabadiwala'}) => {
      'access_token': 'jwt-eco-token',
      'refresh_token': 'jwt-eco-refresh',
      'token_type': 'bearer',
      'expires_in': 1800,
      'user': {
        'id': 'u-eco-1',
        'full_name': 'Vikram Collector',
        'email': 'vikram@example.com',
        'role': role,
        'city': 'Pune',
        'area': 'Kothrud',
        'is_active': true,
        'is_verified': true,
        'created_at': '2026-12-06T00:00:00Z',
        'updated_at': '2026-12-06T00:00:00Z',
      },
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
  });

  test('EcosystemService loads analytics, recyclers, and issues ScrapDNA passport',
      () async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(jsonEncode(_authPayload()), 200)),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'vikram@example.com',
      password: 'Password123!',
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/analytics/summary') {
          return http.Response(
            jsonEncode({
              'scope': 'user:kabadiwala',
              'total_listings': 3,
              'open_listings': 1,
              'completed_pickups': 2,
              'total_verified_weight_kg': 14.5,
              'total_transaction_amount_inr': 620.0,
              'total_vision_scans': 1,
              'total_scrap_dna_passports': 2,
              'verified_recyclers_count': 1,
              'total_recycler_batches': 0,
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/scrap-dna' && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'dna-1',
              'passport_code': 'SDNA-AABBCC1122',
              'qr_payload': 'kabadisetu://scrapdna/SDNA-AABBCC1122',
              'material_category': 'Plastic',
              'weight_kg': 5.0,
              'current_stage': 'listed',
              'events': [
                {
                  'id': 'ev-1',
                  'stage': 'listed',
                  'location': 'Pune',
                  'notes': 'Passport initialized.',
                }
              ],
            }),
            201,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    final summary = await EcosystemService.instance.fetchAnalyticsSummary();
    expect(summary.completedPickups, 2);
    expect(summary.totalVerifiedWeightKg, 14.5);

    final passport = await EcosystemService.instance.issueScrapDna(
      materialCategory: 'Plastic',
      weightKg: 5.0,
    );
    expect(passport.passportCode, 'SDNA-AABBCC1122');
    expect(passport.events.length, 1);
  });

  testWidgets('PickupsScreen displays real pickup requests and transactions',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(jsonEncode(_authPayload()), 200)),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'vikram@example.com',
      password: 'Password123!',
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/pickups') {
          return http.Response(
            jsonEncode([
              {
                'id': 'pickup-101',
                'listing_id': 'lst-1',
                'household_id': 'hh-1',
                'status': 'requested',
                'scheduled_window': 'Today 4-6 PM',
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/pickups/transactions') {
          return http.Response(
            jsonEncode([
              {
                'id': 'tx-1',
                'pickup_id': 'pickup-99',
                'listing_id': 'lst-99',
                'material_category': 'Copper',
                'verified_weight_kg': 2.5,
                'rate_per_kg': 400.0,
                'total_amount_inr': 1000.0,
                'payment_status': 'recorded',
                'reference_code': 'KS-TX-9988',
              }
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const PickupsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Accept Pickup'), findsOneWidget);
    expect(find.textContaining('INR 1000.00'), findsOneWidget);
  });

  testWidgets('ScrapDnaScreen verifies and renders passport timeline',
      (tester) async {
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/scrap-dna/public/SDNA-XYZ123' ||
            request.url.path == '/api/v1/scrap-dna/SDNA-XYZ123') {
          return http.Response(
            jsonEncode({
              'id': 'dna-2',
              'passport_code': 'SDNA-XYZ123',
              'qr_payload': 'kabadisetu://scrapdna/SDNA-XYZ123',
              'material_category': 'Metal',
              'weight_kg': 8.0,
              'current_stage': 'collected',
              'events': [
                {'id': 'e1', 'stage': 'listed', 'location': 'Kothrud'},
                {'id': 'e2', 'stage': 'collected', 'location': 'Hub Gate'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const ScrapDnaScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'SDNA-XYZ123');
    await tester.tap(find.text('Verify Passport'));
    await tester.pumpAndSettle();

    expect(find.text('SDNA-XYZ123'), findsWidgets);
    expect(find.text('Stage: collected'), findsOneWidget);
    expect(find.text('Chain of Custody (2 events)'), findsOneWidget);
  });
}
