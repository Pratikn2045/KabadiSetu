import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/admin/admin_dashboard_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _loginPayload({
  required String id,
  required String role,
  required String name,
}) =>
    {
      'access_token': 'jwt-$role',
      'refresh_token': 'ref-$role',
      'token_type': 'bearer',
      'expires_in': 1800,
      'user': {
        'id': id,
        'full_name': name,
        'email': '$role@kabadisetu.in',
        'role': role,
        'city': 'Pune',
        'area': 'Kothrud',
        'is_active': true,
        'is_verified': true,
        'created_at': '2026-12-06T00:00:00Z',
        'updated_at': '2026-12-06T00:00:00Z',
      },
    };

Future<void> _signInAs({
  required String id,
  required String role,
  required String name,
}) async {
  AuthService.instance.setHttpClientForTest(
    MockClient((_) async => http.Response(
          jsonEncode(_loginPayload(id: id, role: role, name: name)),
          200,
        )),
  );
  await AuthService.instance.signIn(
    emailOrPhone: '$role@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
  });

  testWidgets('Authenticated RecyclersScreen shows live empty & live DB recyclers without static demo cards',
      (tester) async {
    await _signInAs(id: 'hh-1', role: 'household', name: 'Asha');

    // Empty live DB
    EcosystemService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response('[]', 200)),
    );
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const RecyclersScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('GreenCycle Scrap Hub'), findsNothing);
    expect(find.text('No registered recyclers match this filter yet.'), findsOneWidget);

    // Live DB recycler entry
    EcosystemService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode([
              {
                'id': 'rec-1',
                'user_id': 'ru-1',
                'facility_name': 'Sahyadri Live Recovery',
                'city': 'Pune',
                'area': 'Bhosari',
                'accepted_categories': ['Plastic', 'Metal'],
                'operating_hours': '9 AM - 6 PM',
                'doorstep_pickup': true,
                'is_verified': true,
              }
            ]),
            200,
          )),
    );
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Sahyadri Live Recovery'), findsOneWidget);
    expect(find.text('Verified'), findsOneWidget);
    expect(find.text('Sample Recycler Directory (Demo Data)'), findsNothing);
  });

  testWidgets('WasteListingsScreen displays explainable Recycler Matching sheet',
      (tester) async {
    await _signInAs(id: 'hh-1', role: 'household', name: 'Asha');

    ListingService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode([
              {
                'id': 'lst-m1',
                'household_id': 'hh-1',
                'title': 'HDPE Containers',
                'category': 'Plastic',
                'estimated_weight_kg': 5.0,
                'condition': 'clean',
                'status': 'open',
              }
            ]),
            200,
          )),
    );
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/matching/listings/lst-m1') {
          return http.Response(
            jsonEncode({
              'listing_id': 'lst-m1',
              'listing_category': 'Plastic',
              'listing_city': 'Pune',
              'geolocation_available': false,
              'distance_note':
                  'Geolocation coordinates are not stored; distance-based ranking is unavailable.',
              'matches': [
                {
                  'recycler_id': 'r1',
                  'facility_name': 'Verified Eco Plast',
                  'city': 'Pune',
                  'area': 'Kothrud',
                  'accepted_categories': ['Plastic'],
                  'doorstep_pickup': true,
                  'is_verified': true,
                  'suitability_score': 100,
                  'eligible': true,
                  'match_reasons': ['Admin-verified recycling facility (+40)'],
                }
              ],
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const WasteListingsScreen()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Match Recyclers'));
    await tester.pumpAndSettle();

    expect(find.text('Verified Eco Plast'), findsOneWidget);
    expect(find.text('Score 100/100'), findsOneWidget);
    expect(find.textContaining('distance-based ranking is unavailable'), findsOneWidget);
  });

  testWidgets('HomeScreen displays live SQL analytics and activities for signed-in user',
      (tester) async {
    await _signInAs(id: 'hh-1', role: 'household', name: 'Live User');

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/analytics/summary') {
          return http.Response(
            jsonEncode({
              'scope': 'user:household',
              'total_listings': 2,
              'open_listings': 1,
              'completed_pickups': 3,
              'total_verified_weight_kg': 18.5,
              'total_transaction_amount_inr': 520.0,
              'estimated_co2_saved_kg': 12.02,
              'co2_factor_kg_per_kg': 0.65,
              'co2_methodology_note': 'Configurable 0.65 kg CO2e/kg factor',
              'total_vision_scans': 1,
              'total_scrap_dna_passports': 1,
              'verified_recyclers_count': 2,
              'total_recycler_batches': 0,
              'recent_activities': [
                {
                  'id': 'act-1',
                  'kind': 'transaction',
                  'title': 'Settlement: Copper',
                  'status': 'recorded',
                  'weight_kg': 4.5,
                  'amount_inr': 520.0,
                  'created_at': '2026-12-06T00:00:00Z',
                }
              ],
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Analytics'), findsOneWidget);
    expect(find.text('18.5 kg'), findsOneWidget);
    expect(find.text('12.0 kg'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('Settlement: Copper'), findsOneWidget);
    expect(find.text('INR 520.00'), findsOneWidget);
  });

  testWidgets('AdminDashboardScreen blocks non-admin access cleanly',
      (tester) async {
    await _signInAs(id: 'hh-1', role: 'household', name: 'Normal User');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const AdminDashboardScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Access Denied'), findsOneWidget);
  });

  testWidgets('AdminDashboardScreen loads governance tabs for admin',
      (tester) async {
    await _signInAs(id: 'adm-1', role: 'admin', name: 'Super Admin');

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/analytics/summary') {
          return http.Response(
            jsonEncode({
              'scope': 'ecosystem',
              'total_listings': 5,
              'open_listings': 2,
              'completed_pickups': 3,
              'total_verified_weight_kg': 30.0,
              'total_transaction_amount_inr': 900.0,
              'estimated_co2_saved_kg': 19.5,
              'co2_factor_kg_per_kg': 0.65,
              'co2_methodology_note': 'Configurable baseline',
              'total_vision_scans': 2,
              'total_scrap_dna_passports': 4,
              'verified_recyclers_count': 1,
              'total_recycler_batches': 2,
              'recent_activities': [],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/valuation/rates') {
          return http.Response(
            jsonEncode({
              'materials': [
                {
                  'id': 'copper',
                  'name': 'Copper',
                  'category_id': 'metal',
                  'recyclable': true,
                  'rate_per_kg': 410.0,
                  'currency': 'INR',
                  'pricing_source': 'Admin Rate Sheet',
                }
              ],
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const AdminDashboardScreen(key: ValueKey('admin-workspace')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Admin Governance Workspace'), findsOneWidget);
    expect(find.textContaining('Ecosystem SQL Summary (ecosystem)'), findsOneWidget);
    await tester.tap(find.text('Rates'));
    await tester.pumpAndSettle();
    expect(find.text('Copper'), findsOneWidget);
  });
}
