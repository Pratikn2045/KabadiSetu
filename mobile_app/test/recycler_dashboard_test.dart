import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auction_service.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInRecycler() async {
  SharedPreferences.setMockInitialValues({});
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-rec',
            'refresh_token': 'ref-rec',
            'user': {
              'id': 'user-recycler-dash',
              'full_name': 'EcoMill Plant',
              'email': 'plant@kabadisetu.in',
              'role': 'recycler',
              'is_verified': true,
              'is_active': true,
            },
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }),
  );
  await AuthService.instance.signIn(
    emailOrPhone: 'plant@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  tearDown(() async {
    EcosystemService.instance.resetHttpClientForTest();
    AuctionService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    AuthService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets(
    'RecyclerDashboardView displays verified facility, batches, won awards, stage updates, and responsive layouts',
    (WidgetTester tester) async {
      await _signInRecycler();

      var patchedStage = '';

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/recyclers/me')) {
            return http.Response(
              jsonEncode({
                'id': 'rec-1',
                'user_id': 'user-recycler-dash',
                'facility_name': 'GreenCycle Processing Mill',
                'city': 'Pune',
                'area': 'Bhosari MIDC',
                'accepted_categories': ['plastic', 'metal'],
                'doorstep_pickup': true,
                'is_verified': true,
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/recyclers/batches') &&
              req.method == 'GET') {
            return http.Response(
              jsonEncode([
                {
                  'id': 'batch-1',
                  'recycler_user_id': 'user-recycler-dash',
                  'material_category': 'plastic',
                  'intake_weight_kg': 210.5,
                  'processing_stage': 'received',
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/recyclers/batches/batch-1') &&
              req.method == 'PATCH') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            patchedStage = body['processing_stage'] as String;
            return http.Response(
              jsonEncode({
                'id': 'batch-1',
                'recycler_user_id': 'user-recycler-dash',
                'material_category': 'plastic',
                'intake_weight_kg': 210.5,
                'processing_stage': patchedStage,
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/pickups')) {
            return http.Response('[]', 200);
          }
          return http.Response('[]', 200);
        }),
      );

      AuctionService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/auctions/my-awards')) {
            return http.Response(
              jsonEncode({
                'seller_awards': [],
                'recycler_awards': [
                  {
                    'id': 'awd-1',
                    'auction_id': 'auc-1',
                    'winning_bid_id': 'bid-1',
                    'seller_user_id': 'col-1',
                    'recycler_user_id': 'user-recycler-dash',
                    'agreed_amount_total': '6800.00',
                    'agreed_rate_per_unit': '34.00',
                    'awarded_quantity': '200.000',
                    'unit': 'kg',
                    'fulfillment_status': 'dispatched',
                    'payment_status': 'partial',
                    'total_paid_amount': '3000.00',
                    'outstanding_amount': '3800.00',
                    'ledger_synced': true,
                    'awarded_at': '2026-12-22T08:00:00Z',
                    'payments': [],
                    'contributor_payouts': [],
                  },
                ],
                'contributor_payouts': [],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/auctions')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'auc-open-1',
                  'auction_code': 'AUC-701',
                  'auction_kind': 'collective',
                  'seller_user_id': 'col-2',
                  'title': 'Clean HDPE Co-op Lot',
                  'material_category': 'plastic',
                  'quality': 'clean',
                  'quantity': '150.000',
                  'unit': 'kg',
                  'reserve_price_total': '4500.00',
                  'reserve_price_per_unit': '30.00',
                  'status': 'open',
                  'starts_at': '2026-12-22T06:00:00Z',
                  'closes_at': '2026-12-23T06:00:00Z',
                  'created_at': '2026-12-22T06:00:00Z',
                  'updated_at': '2026-12-22T06:00:00Z',
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );

      ListingService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );

      for (final size in const [
        Size(390, 844),
        Size(768, 1024),
        Size(1440, 900),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('GreenCycle Processing Mill'), findsWidgets);
        expect(find.text('1 (210.5 kg)'), findsOneWidget);
        expect(find.text('Clean HDPE Co-op Lot'), findsOneWidget);
        expect(find.textContaining('200.000 kg'), findsOneWidget);
        expect(find.text('Scrap Auctions'), findsWidgets);
        expect(find.text('Safety & Training Resources'), findsWidgets);
        expect(tester.takeException(), isNull);
      }

      // Advance intake batch processing stage right from Recycler dashboard.
      await tester.ensureVisible(find.text('Stage ▾'));
      await tester.tap(find.text('Stage ▾'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quality Inspected'));
      await tester.pumpAndSettle();

      expect(patchedStage, 'quality_inspected');
      expect(find.textContaining('Stage: Quality Inspected'), findsOneWidget);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'RecyclerDashboardView shows Retry banner when batches fail and Setup prompt when profile missing',
    (WidgetTester tester) async {
      await _signInRecycler();

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/recyclers/me')) {
            return http.Response('{"detail": "Profile not found"}', 404);
          }
          if (req.url.path.endsWith('/recyclers/batches')) {
            return http.Response('{"detail": "Intake service down"}', 503);
          }
          return http.Response('[]', 200);
        }),
      );
      AuctionService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );
      ListingService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Complete Your Recycler Facility Profile'),
        findsOneWidget,
      );
      expect(find.text('Set Up Facility'), findsOneWidget);
      expect(find.text('Intake service down'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
