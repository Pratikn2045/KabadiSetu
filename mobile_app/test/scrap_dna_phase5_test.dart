import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';

Future<void> _signIn(String role, String name) async {
  SharedPreferences.setMockInitialValues({});
  await AuthService.instance.signOut(notifyServer: false);
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-$role',
            'refresh_token': 'ref-$role',
            'user': {
              'id': 'user-$role',
              'full_name': name,
              'email': '$role@kabadisetu.in',
              'role': role,
              'city': 'Pune',
              'area': 'Kothrud',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200);
    }),
  );
  await AuthService.instance.signIn(
    emailOrPhone: '$role@kabadisetu.in',
    password: 'Password123!',
  );
}

Map<String, dynamic> _advancedPassportJson({bool chainValid = true}) => {
      'id': 'pp-1',
      'passport_code': 'SDNA-COL1234567',
      'qr_payload': 'kabadisetu://scrapdna/SDNA-COL1234567',
      'source_type': 'collective_pool',
      'material_category': 'plastic',
      'material_grade': 'HDPE',
      'quality': 'clean',
      'weight_kg': 30.0,
      'initial_quantity': '30.000',
      'current_quantity': '29.400',
      'unit': 'kg',
      'origin_city': 'Pune',
      'current_stage': 'recycled_recovered',
      'verification_status': 'evidence_attached',
      'processing_status': 'recycled_recovered',
      'processing_claim_level': 'declared_by_recycler',
      'auction_code': 'AUC-COL1',
      'auction_payment_status': 'unpaid',
      'declared_vs_received_diff_kg': '-0.600',
      'is_expired': false,
      'signature_valid': true,
      'event_chain_valid': chainValid,
      'created_at': '2026-12-20T09:00:00Z',
      'updated_at': '2026-12-20T12:00:00Z',
      'provenance_links': [
        {
          'id': 'prov-1',
          'child_passport_id': 'pp-1',
          'parent_passport_id': 'pp-parent-1',
          'scrap_pool_id': 'pool-1',
          'contributor_user_id': 'user-c1',
          'contributor_name': 'Lead Collector',
          'contributed_quantity': '20.000',
          'unit': 'kg',
          'share_percentage': '66.67',
        },
        {
          'id': 'prov-2',
          'child_passport_id': 'pp-1',
          'parent_passport_id': null,
          'scrap_pool_id': 'pool-1',
          'contributor_user_id': 'user-c2',
          'contributor_name': 'Partner Collector',
          'contributed_quantity': '10.000',
          'unit': 'kg',
          'share_percentage': '33.33',
        },
      ],
      'evidences': [
        {
          'id': 'ev-1',
          'passport_id': 'pp-1',
          'evidence_type': 'weighment_record',
          'title': 'Weighbridge Slip #12',
          'content_type': 'image/png',
          'file_size_bytes': 4096,
          'sha256_digest': 'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789',
          'is_private': true,
          'file_url': '/api/v1/scrap-dna/SDNA-COL1234567/evidence/ev-1/file',
        },
      ],
      'events': [
        {
          'id': 'e1',
          'sequence_no': 1,
          'event_type': 'collective_pool_created',
          'actor_name': 'Lead Collector',
          'actor_role': 'kabadiwala',
          'stage': 'pooled',
          'recorded_quantity': '30.000',
          'verification_status': 'verified',
          'location': 'Pune',
          'notes': 'Collective pool completed',
          'event_hash': 'hash0123456789abcdef',
          'created_at': '2026-12-20T09:00:00Z',
        },
      ],
    };

void main() {
  tearDown(() async {
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets(
      'ScrapDnaScreen displays collective provenance, evidence, auction payment distinction, and recycler processing CTA cleanly across 1440px and 390px',
      (tester) async {
    await _signIn('recycler', 'EcoMill Recycler');

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/scrap-dna/SDNA-COL1234567')) {
          return http.Response(jsonEncode(_advancedPassportJson()), 200);
        }
        if (req.url.path.endsWith('/scrap-dna')) {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 200);
      }),
    );

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const ScrapDnaScreen(initialPassportCode: 'SDNA-COL1234567'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SDNA-COL1234567'), findsWidgets);
    expect(find.text('Event Chain Intact'), findsOneWidget);
    expect(find.textContaining('AUC-COL1 (Payment: unpaid)'), findsOneWidget);
    expect(find.textContaining('Weighbridge Variance: -0.600 kg'), findsOneWidget);
    expect(find.text('Collective Provenance (2 Contributors)'), findsOneWidget);
    expect(find.text('Lead Collector (66.67%)'), findsOneWidget);
    expect(find.text('Verified Evidence (1 Files)'), findsOneWidget);
    expect(find.text('Record Processing'), findsOneWidget);
    expect(find.text('Audit / Certify'), findsNothing);

    // Public QR card dialog redacts private details
    await tester.tap(find.text('Public QR Card'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy-Safe Public QR Card'), findsOneWidget);
    expect(find.textContaining('Private files & personal identities redacted'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // 390px mobile zero overflow check
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('SDNA-COL1234567'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin sees Audit / Certify button and tampered event chain flags clearly',
      (tester) async {
    await _signIn('admin', 'Audit Admin');

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/scrap-dna/SDNA-COL1234567')) {
          return http.Response(
            jsonEncode(_advancedPassportJson(chainValid: false)),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const ScrapDnaScreen(initialPassportCode: 'SDNA-COL1234567'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chain Tampered'), findsOneWidget);
    expect(find.text('Audit / Certify'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
