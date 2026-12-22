import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auction_service.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/collector_business_service.dart';
import 'package:mobile_app/services/collector_pooling_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/offline_voice_store.dart';
import 'package:mobile_app/services/voice_command_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInCollector() async {
  SharedPreferences.setMockInitialValues({});
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-col',
            'refresh_token': 'ref-col',
            'user': {
              'id': 'user-kabadiwala-dash',
              'full_name': 'Suresh Kabadiwala',
              'email': 'suresh@kabadisetu.in',
              'role': 'kabadiwala',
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
    emailOrPhone: 'suresh@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  tearDown(() async {
    CollectorBusinessService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    CollectorPoolingService.instance.resetHttpClientForTest();
    AuctionService.instance.resetHttpClientForTest();
    AuthService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets(
    'CollectorDashboardView renders live Collector KPIs, offline queue banner, Sync Pickups, and responsive widths',
    (WidgetTester tester) async {
      await _signInCollector();

      // Queue one offline voice operation for this collector user.
      await OfflineVoiceStore.instance.enqueueCommand(
        userId: 'user-kabadiwala-dash',
        command: const ParsedVoiceCommand(
          rawText: '10 kg plastic',
          language: 'en',
          intent: VoiceCommandIntent.collection,
          materialCategory: 'plastic',
          quantity: '10',
          unit: 'kg',
        ),
      );

      var syncCalls = 0;

      CollectorBusinessService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/collector/business/sync-pickups')) {
            syncCalls += 1;
            return http.Response(
              jsonEncode({
                'inventory_lots_created': 1,
                'ledger_entries_created': 1,
                'ledger_entries_updated': 0,
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/collector/business/dashboard')) {
            return http.Response(
              jsonEncode({
                'collected_quantity_kg': '125.000',
                'sold_quantity_kg': '40.000',
                'available_inventory_kg': '85.500',
                'sales_revenue_inr': '2400.00',
                'other_income_inr': '0.00',
                'total_revenue_inr': '2400.00',
                'purchase_cost_inr': '900.00',
                'operating_expenses_inr': '150.00',
                'total_expenses_inr': '1050.00',
                'net_profit_inr': '1350.00',
                'receivable_balance_inr': '420.00',
                'payable_balance_inr': '180.00',
                'contacts_count': 6,
                'inventory_lots_count': 4,
                'ledger_entries_count': 9,
                'cashbook_entries_count': 3,
                'sync_summary': {
                  'inventory_lots_created': 0,
                  'ledger_entries_created': 0,
                  'ledger_entries_updated': 0,
                },
                'inventory_by_material': [
                  {
                    'material_category': 'plastic',
                    'unit': 'kg',
                    'available_quantity': '50.500',
                    'initial_quantity': '80.000',
                    'lot_count': 2,
                  },
                  {
                    'material_category': 'paper',
                    'unit': 'kg',
                    'available_quantity': '35.000',
                    'initial_quantity': '45.000',
                    'lot_count': 2,
                  },
                ],
                'recent_transactions': [
                  {
                    'id': 'tx-1',
                    'source_type': 'sale',
                    'entry_date': '2026-12-22',
                    'material_category': 'plastic',
                    'contact_name': 'Green Cycle Mill',
                    'total_amount': '1200.00',
                    'amount_paid': '1200.00',
                    'balance_due': '0.00',
                    'category_or_mode': 'upi',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/pickups')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'pk-1',
                  'listing_id': 'lst-1',
                  'listing_title': 'Clean PET Bundle',
                  'status': 'scheduled',
                  'agreed_rate_per_kg': 22.0,
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/offers')) {
            return http.Response('[]', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      ListingService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/listings')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'lst-open-1',
                  'household_user_id': 'hh-1',
                  'title': 'Dry Cardboard Boxes',
                  'category': 'paper',
                  'estimated_weight_kg': 14.0,
                  'status': 'open',
                  'city': 'Pune',
                  'created_at': '2026-12-22T09:00:00Z',
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );

      CollectorPoolingService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/my-matches')) {
            return http.Response(
              jsonEncode({
                'collector_user_id': 'user-kabadiwala-dash',
                'geolocation_available': false,
                'distance_note': 'City/area match',
                'recommendations': [
                  {
                    'pool_id': 'pool-1',
                    'group_id': 'grp-1',
                    'group_name': 'Katraj Collectors Co-op',
                    'title': 'Plastic Co-op Pool',
                    'material_category': 'plastic',
                    'accepted_quality': 'clean',
                    'unit': 'kg',
                    'status': 'open',
                    'target_quantity': '100.000',
                    'remaining_to_target': '40.000',
                    'my_compatible_available_quantity': '50.500',
                    'participation_status': 'recommended',
                    'suitability_score': 92,
                    'match_reasons': ['Matching PET plastic stock available'],
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{"detail": "Not found"}', 404);
        }),
      );

      AuctionService.instance.setHttpClientForTest(
        MockClient((req) async => http.Response('[]', 200)),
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

        expect(find.textContaining('Suresh Kabadiwala'), findsWidgets);
        expect(find.text('85.5 kg'), findsOneWidget);
        expect(find.text('₹1350'), findsOneWidget);
        expect(find.text('₹420 due in'), findsOneWidget);
        expect(find.text('PLASTIC'), findsOneWidget);
        expect(find.text('Clean PET Bundle'), findsOneWidget);
        expect(find.text('Dry Cardboard Boxes'), findsOneWidget);
        expect(
          find.textContaining('offline voice record(s) queued'),
          findsOneWidget,
        );
        expect(find.text('Collector Business Hub'), findsWidgets);
        expect(find.text('Collective Scrap Pooling'), findsWidgets);
        expect(find.text('Scrap Auctions'), findsWidgets);
        expect(find.text('Worker Training & Welfare'), findsWidgets);
        expect(tester.takeException(), isNull);
      }

      // Trigger Sync Pickups from the header action.
      await tester.tap(find.text('Sync Pickups'));
      await tester.pumpAndSettle();
      expect(syncCalls, 1);
      expect(find.textContaining('Synced: 1 stock lots'), findsOneWidget);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'CollectorDashboardView shows honest Retry banner when CollectorBusinessService fails without hiding actions',
    (WidgetTester tester) async {
      await _signInCollector();

      CollectorBusinessService.instance.setHttpClientForTest(
        MockClient(
          (_) async => http.Response('{"detail": "Service down"}', 503),
        ),
      );
      EcosystemService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );
      ListingService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );
      CollectorPoolingService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );
      AuctionService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Service down'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Collector Business Hub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
