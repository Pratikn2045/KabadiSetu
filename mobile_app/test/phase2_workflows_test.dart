import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/waste_image_picker_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _testPngBytes = Uint8List.fromList(<int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130,
]);

class _FakeListingImagePicker extends WasteImagePickerService {
  @override
  Future<PickedWasteImage?> pickFromGallery() async {
    return PickedWasteImage(
      bytes: _testPngBytes,
      fileName: 'kitchen_pet.png',
      format: 'PNG',
    );
  }
}

Map<String, dynamic> _authResponse({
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

  testWidgets('Household attaches waste image and publishes listing via multipart API',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authResponse(id: 'hh-img', role: 'household', name: 'Priya'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'household@kabadisetu.in',
      password: 'Password123!',
    );

    bool imageUploaded = false;
    ListingService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/listings' && request.method == 'GET') {
          return http.Response('[]', 200);
        }
        if (request.url.path == '/api/v1/listings' &&
            request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'lst-img-1',
              'household_id': 'hh-img',
              'title': 'Clean Plastic Jars',
              'category': 'Plastic',
              'estimated_weight_kg': 3.5,
              'condition': 'clean',
              'status': 'open',
              'created_at': '2026-12-06T00:00:00Z',
              'updated_at': '2026-12-06T00:00:00Z',
            }),
            201,
          );
        }
        if (request.url.path == '/api/v1/listings/lst-img-1/image' &&
            request.method == 'POST') {
          imageUploaded = true;
          return http.Response(
            jsonEncode({
              'id': 'lst-img-1',
              'household_id': 'hh-img',
              'title': 'Clean Plastic Jars',
              'category': 'Plastic',
              'estimated_weight_kg': 3.5,
              'condition': 'clean',
              'status': 'open',
              'image_url': '/api/v1/listings/lst-img-1/image',
              'created_at': '2026-12-06T00:00:00Z',
              'updated_at': '2026-12-06T00:00:00Z',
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
        home: WasteListingsScreen(
          imagePickerService: _FakeListingImagePicker(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Post Scrap'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Listing Title'),
      'Clean Plastic Jars',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Est. Weight (kg)'),
      '3.5',
    );

    final attachBtn = find.text('Attach Waste Photo (optional)');
    await tester.ensureVisible(attachBtn);
    await tester.tap(attachBtn);
    await tester.pumpAndSettle();
    expect(find.text('Photo Ready: kitchen_pet.png'), findsOneWidget);

    final pubBtn = find.text('Publish');
    await tester.ensureVisible(pubBtn);
    await tester.tap(pubBtn);
    await tester.pumpAndSettle();

    expect(imageUploaded, isTrue);
    expect(find.text('Clean Plastic Jars'), findsOneWidget);
  });

  testWidgets('PickupsScreen calculates and displays total settled earnings',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authResponse(id: 'kab-earn', role: 'kabadiwala', name: 'Suresh'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'kabadiwala@kabadisetu.in',
      password: 'Password123!',
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/pickups') {
          return http.Response('[]', 200);
        }
        if (request.url.path == '/api/v1/pickups/transactions') {
          return http.Response(
            jsonEncode([
              {
                'id': 'tx-1',
                'pickup_id': 'p-1',
                'listing_id': 'l-1',
                'material_category': 'Plastic',
                'verified_weight_kg': 6.0,
                'rate_per_kg': 24.0,
                'total_amount_inr': 144.0,
                'payment_status': 'confirmed',
                'reference_code': 'KS-TX-144',
              },
              {
                'id': 'tx-2',
                'pickup_id': 'p-2',
                'listing_id': 'l-2',
                'material_category': 'Metal',
                'verified_weight_kg': 2.0,
                'rate_per_kg': 50.0,
                'total_amount_inr': 100.0,
                'payment_status': 'confirmed',
                'reference_code': 'KS-TX-100',
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const PickupsScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Verified Transactions (2)'), findsOneWidget);
    expect(find.text('Total Settled Value: ₹244.00'), findsOneWidget);
  });

  testWidgets('RecyclersScreen My Facility sheet provides shortcuts to listings and transactions',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authResponse(id: 'rec-2', role: 'recycler', name: 'Recycler Pro'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'recycler@kabadisetu.in',
      password: 'Password123!',
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/recyclers/me') {
          return http.Response(
            jsonEncode({
              'id': 'rp-2',
              'user_id': 'rec-2',
              'facility_name': 'Sahyadri Polymers',
              'accepted_categories': ['Plastic'],
              'doorstep_pickup': true,
              'is_verified': true,
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const RecyclersScreen()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('My Facility'));
    await tester.pumpAndSettle();

    expect(find.text('Collector Auctions'), findsOneWidget);
    expect(find.text('Intake Pickups & Transactions'), findsOneWidget);
    expect(find.text('Eligible Listings'), findsNothing);
  });
}
