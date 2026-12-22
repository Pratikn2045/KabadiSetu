import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _authUser({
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
        'email': '$role@example.com',
        'role': role,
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
    ListingService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
  });

  testWidgets('Kabadiwala sees open listing and submits rate offer',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authUser(id: 'k-1', role: 'kabadiwala', name: 'Raju Collector'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'kabadiwala@example.com',
      password: 'Password123!',
    );

    ListingService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode([
              {
                'id': 'lst-open-1',
                'household_id': 'h-1',
                'title': 'Newspaper Stack',
                'category': 'Paper & Cardboard',
                'estimated_weight_kg': 10.0,
                'condition': 'clean',
                'status': 'open',
              }
            ]),
            200,
          )),
    );

    double? postedRate;
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/offers' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          postedRate = (body['offered_rate_per_kg'] as num).toDouble();
          return http.Response(
            jsonEncode({
              'id': 'off-1',
              'listing_id': 'lst-open-1',
              'kabadiwala_id': 'k-1',
              'kabadiwala_name': 'Raju Collector',
              'offered_rate_per_kg': postedRate,
              'estimated_total_inr': (postedRate ?? 0) * 10.0,
              'status': 'pending',
              'created_at': '2026-12-06T00:00:00Z',
              'updated_at': '2026-12-06T00:00:00Z',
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
        home: const WasteListingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Make Offer'), findsOneWidget);
    await tester.tap(find.text('Make Offer'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ).first,
      '15.5',
    );
    await tester.tap(find.text('Submit Offer'));
    await tester.pumpAndSettle();

    expect(postedRate, 15.5);
    expect(find.textContaining('Est. INR 155.00'), findsOneWidget);
  });

  testWidgets('Household views received Kabadiwala offer and accepts assignment',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authUser(id: 'h-1', role: 'household', name: 'Asha Home'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'household@example.com',
      password: 'Password123!',
    );

    String listingStatus = 'open';
    ListingService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode([
              {
                'id': 'lst-open-2',
                'household_id': 'h-1',
                'title': 'Copper Wire Bundle',
                'category': 'Metal',
                'estimated_weight_kg': 4.0,
                'condition': 'clean',
                'status': listingStatus,
              }
            ]),
            200,
          )),
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/offers' && request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'off-2',
                'listing_id': 'lst-open-2',
                'kabadiwala_id': 'k-2',
                'kabadiwala_name': 'Vikram Collector',
                'offered_rate_per_kg': 420.0,
                'estimated_total_inr': 1680.0,
                'status': 'pending',
                'created_at': '2026-12-06T00:00:00Z',
                'updated_at': '2026-12-06T00:00:00Z',
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/offers/off-2/accept') {
          listingStatus = 'assigned';
          return http.Response(
            jsonEncode({
              'id': 'off-2',
              'listing_id': 'lst-open-2',
              'kabadiwala_id': 'k-2',
              'offered_rate_per_kg': 420.0,
              'estimated_total_inr': 1680.0,
              'status': 'accepted',
              'pickup_id': 'p-2',
              'created_at': '2026-12-06T00:00:00Z',
              'updated_at': '2026-12-06T00:00:00Z',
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
        home: const WasteListingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('View Offers'));
    await tester.pumpAndSettle();

    expect(find.textContaining('INR 420.00/kg'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();

    expect(find.text('Assigned'), findsOneWidget);
  });
}
