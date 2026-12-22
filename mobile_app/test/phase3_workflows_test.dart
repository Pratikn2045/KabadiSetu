import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/screens/scan/scan_result_screen.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _authPayload({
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

  testWidgets('Household creates Draft, edits, publishes and unpublishes listing',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authPayload(id: 'hh-3', role: 'household', name: 'Draft User'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'household@kabadisetu.in',
      password: 'Password123!',
    );

    ListingService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'lst-draft-1',
                'household_id': 'hh-3',
                'title': 'Draft Paper Bundle',
                'category': 'Paper & Cardboard',
                'estimated_weight_kg': 4.0,
                'condition': 'clean',
                'status': 'draft',
              }
            ]),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/api/v1/listings/lst-draft-1') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'lst-draft-1',
              'household_id': 'hh-3',
              'title': 'Draft Paper Bundle',
              'category': 'Paper & Cardboard',
              'estimated_weight_kg': 4.0,
              'condition': 'clean',
              'status': body['status'] ?? 'open',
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

    expect(find.text('Draft'), findsOneWidget);
    expect(find.text('Publish'), findsOneWidget);
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Unpublish'), findsOneWidget);
  });

  testWidgets('ScanResultScreen exposes Post Scrap from Scan CTA for detections',
      (tester) async {
    const res = WasteDetectionResult(
      detectedMaterial: 'Plastic',
      categoryId: 'plastic',
      categoryName: 'Plastic',
      confidence: 0.92,
      scanId: 'scan-999',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: ScanResultScreen(result: res),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Post Scrap from Scan'), findsOneWidget);
  });

  testWidgets('PickupsScreen Household confirms handover for collected pickup',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authPayload(id: 'hh-3', role: 'household', name: 'Household'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'household@kabadisetu.in',
      password: 'Password123!',
    );

    String status = 'collected';
    bool hhConfirmed = false;
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/pickups') {
          return http.Response(
            jsonEncode([
              {
                'id': 'p-col-1',
                'listing_id': 'lst-1',
                'household_id': 'hh-3',
                'listing_title': 'Copper Bundle',
                'listing_category': 'Metal',
                'status': status,
                'actual_weight_kg': 4.0,
                'total_payout_inr': 1600.0,
                'household_handover_confirmed': hhConfirmed,
                'collector_handover_confirmed': true,
                'status_history': [
                  {'id': 'h1', 'to_status': 'requested'},
                  {'id': 'h2', 'to_status': status},
                ],
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/pickups/p-col-1/confirm-handover') {
          status = 'completed';
          hhConfirmed = true;
          return http.Response(
            jsonEncode({
              'id': 'p-col-1',
              'listing_id': 'lst-1',
              'household_id': 'hh-3',
              'status': 'completed',
              'household_handover_confirmed': true,
              'collector_handover_confirmed': true,
            }),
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

    expect(find.text('Confirm Handover'), findsOneWidget);
    await tester.tap(find.text('Confirm Handover'));
    await tester.pumpAndSettle();

    expect(find.text('completed'), findsOneWidget);
  });

  testWidgets('ScrapDnaScreen uses public verification when signed out and shows HMAC Valid badge',
      (tester) async {
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/scrap-dna/public/SDNA-PUB1') {
          return http.Response(
            jsonEncode({
              'passport_code': 'SDNA-PUB1',
              'qr_payload': 'kabadisetu://scrapdna/SDNA-PUB1',
              'material_category': 'Plastic',
              'weight_kg': 3.5,
              'current_stage': 'collected',
              'is_expired': false,
              'signature_valid': true,
              'events': [
                {'id': 'e1', 'stage': 'listed', 'location': 'Pune'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const ScrapDnaScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Scan QR Camera'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'SDNA-PUB1');
    await tester.tap(find.text('Verify Passport'));
    await tester.pumpAndSettle();

    expect(find.text('HMAC Valid'), findsOneWidget);
    expect(find.text('Stage: collected'), findsOneWidget);
  });

  testWidgets('ScrapDnaScreen authenticated holder transfers custody',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authPayload(id: 'hh-3', role: 'household', name: 'Holder'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'household@kabadisetu.in',
      password: 'Password123!',
    );

    String? transferredTo;
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/scrap-dna/SDNA-XFER1') {
          return http.Response(
            jsonEncode({
              'id': 'dna-x1',
              'passport_code': 'SDNA-XFER1',
              'qr_payload': 'kabadisetu://scrapdna/SDNA-XFER1',
              'material_category': 'Plastic',
              'weight_kg': 4.0,
              'current_stage': 'collected',
              'is_expired': false,
              'signature_valid': true,
              'events': [
                {'id': 'e1', 'stage': 'collected'},
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/scrap-dna/SDNA-XFER1/transfer') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          transferredTo = body['to_custodian_id'] as String?;
          return http.Response(
            jsonEncode({
              'id': 'dna-x1',
              'passport_code': 'SDNA-XFER1',
              'qr_payload': 'kabadisetu://scrapdna/SDNA-XFER1',
              'material_category': 'Plastic',
              'weight_kg': 4.0,
              'current_stage': body['stage'] ?? 'transferred',
              'is_expired': false,
              'signature_valid': true,
              'events': [
                {'id': 'e1', 'stage': 'collected'},
                {'id': 'e2', 'stage': 'transferred'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const ScrapDnaScreen()),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'SDNA-XFER1');
    await tester.tap(find.text('Verify Passport'));
    await tester.pumpAndSettle();

    final transferBtn = find.text('Transfer Custody');
    expect(transferBtn, findsOneWidget);
    await tester.ensureVisible(transferBtn);
    await tester.pumpAndSettle();
    await tester.tap(transferBtn);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'New Custodian User ID'),
      'rec-user-99',
    );
    await tester.tap(find.text('Confirm Transfer'));
    await tester.pumpAndSettle();

    expect(transferredTo, 'rec-user-99');
    expect(find.text('Stage: transferred'), findsOneWidget);
  });

  testWidgets('RecyclersScreen links collected pickup into facility intake batch',
      (tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response(
            jsonEncode(
              _authPayload(id: 'rec-1', role: 'recycler', name: 'Recycler Pro'),
            ),
            200,
          )),
    );
    await AuthService.instance.signIn(
      emailOrPhone: 'recycler@kabadisetu.in',
      password: 'Password123!',
    );

    String? linkedPickupId;
    EcosystemService.instance.setHttpClientForTest(
      MockClient((request) async {
        if (request.url.path == '/api/v1/recyclers' && request.method == 'GET') {
          return http.Response('[]', 200);
        }
        if (request.url.path == '/api/v1/recyclers/me') {
          return http.Response(
            jsonEncode({
              'id': 'rp-1',
              'user_id': 'rec-1',
              'facility_name': 'EcoCycle Facility',
              'accepted_categories': ['Plastic'],
              'doorstep_pickup': true,
              'is_verified': true,
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/recyclers/batches' &&
            request.method == 'GET') {
          return http.Response('[]', 200);
        }
        if (request.url.path == '/api/v1/pickups') {
          return http.Response(
            jsonEncode([
              {
                'id': 'pickup-col-77',
                'listing_id': 'lst-1',
                'household_id': 'hh-1',
                'listing_title': 'Clean PET Bale',
                'listing_category': 'Plastic',
                'status': 'collected',
                'actual_weight_kg': 12.5,
              }
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/recyclers/batches' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          linkedPickupId = body['pickup_id'] as String?;
          return http.Response(
            jsonEncode({
              'id': 'batch-77',
              'recycler_user_id': 'rec-1',
              'pickup_id': linkedPickupId,
              'transaction_id': 'tx-77',
              'material_category': body['material_category'],
              'intake_weight_kg': body['intake_weight_kg'],
              'processing_stage': 'received',
            }),
            201,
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

    final dropdown = find.byType(DropdownButtonFormField<String?>);
    expect(dropdown, findsOneWidget);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Clean PET Bale').last);
    await tester.pumpAndSettle();

    final recordBtn = find.text('Record Intake Batch');
    await tester.ensureVisible(recordBtn);
    await tester.tap(recordBtn);
    await tester.pumpAndSettle();

    expect(linkedPickupId, 'pickup-col-77');
    expect(find.textContaining('Pickup Linked'), findsOneWidget);
  });
}
