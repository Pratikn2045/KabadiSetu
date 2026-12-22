import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/listing_model.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _authTokenJson({String role = 'household'}) => {
      'access_token': 'jwt-access',
      'refresh_token': 'jwt-refresh',
      'token_type': 'bearer',
      'expires_in': 1800,
      'user': {
        'id': 'user-1',
        'full_name': 'Aarav Sharma',
        'email': 'aarav@example.com',
        'role': role,
        'city': 'Pune',
        'area': 'Kothrud',
        'is_active': true,
        'is_verified': false,
        'created_at': '2026-12-06T00:00:00Z',
        'updated_at': '2026-12-06T00:00:00Z',
      },
    };

Map<String, dynamic> _listingJson({
  String id = 'lst-1',
  String status = 'open',
}) =>
    {
      'id': id,
      'household_id': 'user-1',
      'title': 'Clean PET Bottles',
      'category': 'Plastic',
      'estimated_weight_kg': 4.5,
      'condition': 'clean',
      'city': 'Pune',
      'area': 'Kothrud',
      'preferred_time_slot': 'Morning 9 AM - 12 PM',
      'status': status,
      'created_at': '2026-12-06T00:00:00Z',
      'updated_at': '2026-12-06T00:00:00Z',
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
  });

  test('ListingService creates, lists, and cancels waste listings via API',
      () async {
    AuthService.instance.setHttpClientForTest(
      MockClient((request) async {
        return http.Response(jsonEncode(_authTokenJson()), 200);
      }),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'aarav@example.com',
      password: 'Password123!',
    );

    ListingService.instance.setHttpClientForTest(
      MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer jwt-access');
        if (request.method == 'POST' && request.url.path == '/api/v1/listings') {
          return http.Response(jsonEncode(_listingJson()), 201);
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/listings') {
          return http.Response(jsonEncode([_listingJson()]), 200);
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/v1/listings/lst-1') {
          return http.Response(
            jsonEncode(_listingJson(status: 'cancelled')),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final created = await ListingService.instance.createListing(
      title: 'Clean PET Bottles',
      category: 'Plastic',
      estimatedWeightKg: 4.5,
    );
    expect(created.id, 'lst-1');
    expect(created.status, ListingStatus.open);

    final fetched = await ListingService.instance.fetchListings();
    expect(fetched.length, 1);

    final cancelled = await ListingService.instance.cancelListing('lst-1');
    expect(cancelled.status, ListingStatus.cancelled);
  });

  testWidgets('WasteListingsScreen prompts guests to sign in', (tester) async {
    await AuthService.instance.continueAsGuest();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const WasteListingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign In Required'), findsOneWidget);
    expect(find.text('Go to Sign In'), findsOneWidget);
  });

  testWidgets('WasteListingsScreen loads real listings and allows posting',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(jsonEncode(_authTokenJson()), 200)),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'aarav@example.com',
      password: 'Password123!',
    );

    ListingService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode([_listingJson()]), 200);
        }
        return http.Response('{}', 404);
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
    expect(find.text('Post Scrap'), findsOneWidget);
    expect(find.text('Cancel Listing'), findsOneWidget);
  });
}
