import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/home/household_history_screen.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInHousehold() async {
  SharedPreferences.setMockInitialValues({});
  await AuthService.instance.signOut(notifyServer: false);
  AuthService.instance.setHttpClientForTest(
    MockClient(
      (_) async => http.Response(
        jsonEncode({
          'access_token': 'jwt-hh-history',
          'refresh_token': 'ref-hh-history',
          'user': {
            'id': 'hh-hist-1',
            'full_name': 'Meera Household',
            'email': 'meera@kabadisetu.in',
            'role': 'household',
            'city': 'Pune',
            'area': 'Baner',
            'is_active': true,
            'is_verified': true,
          },
        }),
        200,
      ),
    ),
  );
  await AuthService.instance.signIn(
    emailOrPhone: 'meera@kabadisetu.in',
    password: 'Password123!',
  );
}

void _setupPopulatedHistoryMocks() {
  ListingService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/listings')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'lst-open-1',
              'household_id': 'hh-hist-1',
              'title': 'Clean Newspapers',
              'category': 'Paper & Cardboard',
              'estimated_weight_kg': 8.0,
              'condition': 'clean',
              'area': 'Baner',
              'status': 'open',
              'created_at': '2026-12-22T09:00:00Z',
              'updated_at': '2026-12-22T09:00:00Z',
            },
            {
              'id': 'lst-done-1',
              'household_id': 'hh-hist-1',
              'title': 'Sorted PET Bottles',
              'category': 'Plastic',
              'estimated_weight_kg': 12.0,
              'condition': 'clean',
              'area': 'Baner',
              'status': 'completed',
              'created_at': '2026-12-20T09:00:00Z',
              'updated_at': '2026-12-21T11:00:00Z',
            },
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    }),
  );

  EcosystemService.instance.setHttpClientForTest(
    MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/pickups')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'pk-completed-1',
              'listing_id': 'lst-done-1',
              'household_id': 'hh-hist-1',
              'listing_title': 'Sorted PET Bottles',
              'listing_category': 'Plastic',
              'status': 'completed',
              'actual_weight_kg': 11.5,
              'agreed_rate_per_kg': 30.0,
              'total_payout_inr': 345.0,
              'household_handover_confirmed': true,
              'collector_handover_confirmed': true,
              'created_at': '2026-12-20T10:00:00Z',
              'completed_at': '2026-12-21T11:00:00Z',
              'status_history': [
                {'id': 'h1', 'to_status': 'requested'},
                {'id': 'h2', 'to_status': 'collected'},
                {'id': 'h3', 'to_status': 'completed'},
              ],
            },
            {
              'id': 'pk-cancelled-1',
              'listing_id': 'lst-open-1',
              'household_id': 'hh-hist-1',
              'listing_title': 'Evening Pickup Attempt',
              'listing_category': 'Paper & Cardboard',
              'status': 'cancelled',
              'created_at': '2026-12-19T15:00:00Z',
              'updated_at': '2026-12-19T16:00:00Z',
            },
            {
              'id': 'pk-rejected-1',
              'listing_id': 'lst-open-1',
              'household_id': 'hh-hist-1',
              'listing_title': 'Morning Disputed Slot',
              'listing_category': 'Paper & Cardboard',
              'status': 'rejected',
              'created_at': '2026-12-18T12:00:00Z',
              'updated_at': '2026-12-18T12:30:00Z',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/pickups/transactions')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'tx-1',
              'pickup_id': 'pk-completed-1',
              'listing_id': 'lst-done-1',
              'material_category': 'Plastic',
              'verified_weight_kg': 11.5,
              'rate_per_kg': 30.0,
              'total_amount_inr': 345.0,
              'payment_status': 'confirmed',
              'reference_code': 'KS-TX-PET001',
              'created_at': '2026-12-21T11:00:00Z',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/scrap-dna')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'pp-1',
              'passport_code': 'SDNA-HIST01',
              'qr_payload': 'kabadisetu://scrapdna/SDNA-HIST01',
              'source_type': 'listing',
              'listing_id': 'lst-done-1',
              'pickup_id': 'pk-completed-1',
              'material_category': 'Plastic',
              'weight_kg': 11.5,
              'current_stage': 'completed',
              'verification_status': 'custody_verified',
              'signature_valid': true,
              'created_at': '2026-12-21T11:05:00Z',
              'events': [],
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/scrap-dna/SDNA-HIST01') ||
          path.endsWith('/scrap-dna/public/SDNA-HIST01')) {
        return http.Response(
          jsonEncode({
            'id': 'pp-1',
            'passport_code': 'SDNA-HIST01',
            'qr_payload': 'kabadisetu://scrapdna/SDNA-HIST01',
            'source_type': 'listing',
            'listing_id': 'lst-done-1',
            'pickup_id': 'pk-completed-1',
            'material_category': 'Plastic',
            'weight_kg': 11.5,
            'current_stage': 'completed',
            'verification_status': 'custody_verified',
            'signature_valid': true,
            'events': [],
          }),
          200,
        );
      }
      if (path.endsWith('/analytics/summary')) {
        return http.Response(
          jsonEncode({
            'scope': 'user:household',
            'total_listings': 2,
            'open_listings': 1,
            'completed_pickups': 1,
            'total_verified_weight_kg': 11.5,
            'total_transaction_amount_inr': 345.0,
            'estimated_co2_saved_kg': 7.48,
            'co2_factor_kg_per_kg': 0.65,
            'co2_methodology_note': 'Estimated using configurable average CO2e avoidance multiplier (0.65 kg CO2e saved per kg of verified recycled weight).',
            'total_vision_scans': 1,
            'total_scrap_dna_passports': 1,
            'verified_recyclers_count': 2,
            'total_recycler_batches': 0,
            'recent_activities': [],
          }),
          200,
        );
      }
      return http.Response('[]', 200);
    }),
  );
}

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
  });

  group('Household Chunk 3: History, Timeline, Impact & Isolation Tests', () {
    testWidgets('Blocks private data in Guest mode without making API calls', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      int networkCalls = 0;
      EcosystemService.instance.setHttpClientForTest(
        MockClient((_) async {
          networkCalls++;
          return http.Response('[]', 200);
        }),
      );
      ListingService.instance.setHttpClientForTest(
        MockClient((_) async {
          networkCalls++;
          return http.Response('[]', 200);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const HouseholdHistoryScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(networkCalls, 0);
      expect(find.text('Sign In to View Recycling History'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Handles empty state cleanly with zero fabricated metrics', (
      WidgetTester tester,
    ) async {
      await _signInHousehold();
      ListingService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );
      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/analytics/summary')) {
            return http.Response(
              jsonEncode({
                'scope': 'user:household',
                'total_listings': 0,
                'open_listings': 0,
                'completed_pickups': 0,
                'total_verified_weight_kg': 0.0,
                'total_transaction_amount_inr': 0.0,
                'estimated_co2_saved_kg': 0.0,
                'co2_factor_kg_per_kg': 0.65,
                'co2_methodology_note': '0.65 kg CO2e/kg benchmark',
                'total_vision_scans': 0,
                'total_scrap_dna_passports': 0,
                'verified_recyclers_count': 0,
                'total_recycler_batches': 0,
                'recent_activities': [],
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
          home: const HouseholdHistoryScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No recycling activity recorded yet'), findsOneWidget);
      expect(find.text('0.0 kg'), findsWidgets);
      // Must not display CO2 banner when verified weight is 0
      expect(find.textContaining('Estimated CO₂e Avoidance'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Handles API failure and Retry recovery cleanly', (
      WidgetTester tester,
    ) async {
      await _signInHousehold();
      bool shouldFail = true;
      ListingService.instance.setHttpClientForTest(
        MockClient((_) async {
          if (shouldFail) {
            return http.Response('{"detail":"DB unavailable"}', 503);
          }
          return http.Response('[]', 200);
        }),
      );
      EcosystemService.instance.setHttpClientForTest(
        MockClient((_) async => http.Response('[]', 200)),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const HouseholdHistoryScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unable to Load Recycling History'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('No recycling activity recorded yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Displays verified vs estimated metrics, material breakdown, filters, statuses, and detail navigation across viewports',
      (WidgetTester tester) async {
        for (final size in const [
          Size(390, 844),
          Size(768, 1024),
          Size(1440, 900),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await _signInHousehold();
          _setupPopulatedHistoryMocks();

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HouseholdHistoryScreen(),
            ),
          );
          await tester.pumpAndSettle();

          // Verified vs Estimated labels & genuine metrics
          expect(find.text('11.5 kg'), findsOneWidget);
          expect(find.text('VERIFIED'), findsOneWidget);
          expect(find.text('8.0 kg'), findsOneWidget);
          expect(find.text('ESTIMATED'), findsOneWidget);
          expect(find.text('INR 345.00'), findsOneWidget);
          expect(find.text('Confirmed Earnings'), findsOneWidget);
          expect(find.text('1 Completed'), findsOneWidget);
          expect(
            find.textContaining('Estimated CO₂e Avoidance: 7.48 kg'),
            findsOneWidget,
          );
          expect(find.text('Plastic (1 tx)'), findsOneWidget);
          expect(find.text('11.5 kg verified'), findsOneWidget);
          expect(find.text('Confirmed: INR 345.00'), findsOneWidget);
          expect(find.textContaining('KS-TX-PET001'), findsOneWidget);
          expect(find.textContaining('REJECTED'), findsWidgets);

          expect(tester.takeException(), isNull);

          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }

        // Test interactive filters & navigation at Desktop width
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _signInHousehold();
        _setupPopulatedHistoryMocks();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HouseholdHistoryScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Filter: Transactions only
        await tester.ensureVisible(
          find.widgetWithText(ChoiceChip, 'Transactions'),
        );
        await tester.tap(find.widgetWithText(ChoiceChip, 'Transactions'));
        await tester.pumpAndSettle();
        expect(find.text('Settlement • Plastic'), findsOneWidget);
        expect(find.text('Clean Newspapers'), findsNothing);

        // Navigate from Transaction item -> PickupsScreen
        await tester.ensureVisible(find.text('Settlement • Plastic'));
        await tester.tap(find.text('Settlement • Plastic'));
        await tester.pumpAndSettle();
        expect(find.byType(PickupsScreen), findsOneWidget);
        Navigator.of(tester.element(find.byType(PickupsScreen))).pop();
        await tester.pumpAndSettle();

        // Filter: Listings only -> tap Listing -> WasteListingsScreen
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Listings'));
        await tester.tap(find.widgetWithText(ChoiceChip, 'Listings'));
        await tester.pumpAndSettle();
        expect(find.text('Clean Newspapers'), findsOneWidget);
        await tester.tap(find.text('Clean Newspapers'));
        await tester.pumpAndSettle();
        expect(find.byType(WasteListingsScreen), findsOneWidget);
        Navigator.of(tester.element(find.byType(WasteListingsScreen))).pop();
        await tester.pumpAndSettle();

        // Filter: ScrapDNA only -> tap ScrapDNA item -> ScrapDnaScreen
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'ScrapDNA'));
        await tester.tap(find.widgetWithText(ChoiceChip, 'ScrapDNA'));
        await tester.pumpAndSettle();
        expect(find.text('ScrapDNA SDNA-HIST01'), findsOneWidget);
        await tester.tap(find.text('ScrapDNA SDNA-HIST01'));
        await tester.pumpAndSettle();
        expect(find.byType(ScrapDnaScreen), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Separates confirmed vs unconfirmed recorded payouts and keeps verified weight independent of payment status',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _signInHousehold();
        ListingService.instance.setHttpClientForTest(
          MockClient(
            (_) async => http.Response(
              jsonEncode([
                {
                  'id': 'lst-est-1',
                  'household_id': 'hh-hist-1',
                  'title': 'Estimated Glass Jars',
                  'category': 'Glass',
                  'estimated_weight_kg': 9.0,
                  'condition': 'clean',
                  'status': 'open',
                },
              ]),
              200,
            ),
          ),
        );
        EcosystemService.instance.setHttpClientForTest(
          MockClient((req) async {
            final path = req.url.path;
            if (path.endsWith('/pickups/transactions')) {
              return http.Response(
                jsonEncode([
                  {
                    'id': 'tx-confirmed',
                    'pickup_id': 'pk-1',
                    'listing_id': 'lst-1',
                    'material_category': 'Plastic',
                    'verified_weight_kg': 11.5,
                    'rate_per_kg': 30.0,
                    'total_amount_inr': 345.0,
                    'payment_status': 'confirmed',
                    'reference_code': 'KS-CONF-1',
                    'created_at': '2026-12-22T10:00:00Z',
                  },
                  {
                    'id': 'tx-recorded',
                    'pickup_id': 'pk-2',
                    'listing_id': 'lst-2',
                    'material_category': 'Metal',
                    'verified_weight_kg': 5.0,
                    'rate_per_kg': 40.0,
                    'total_amount_inr': 200.0,
                    'payment_status': 'recorded',
                    'reference_code': 'KS-REC-2',
                    'created_at': '2026-12-22T11:00:00Z',
                  },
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
            home: const HouseholdHistoryScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Verified weight counts BOTH weighed transactions (11.5 + 5.0 = 16.5 kg), not estimated 9.0 kg
        expect(find.text('16.5 kg'), findsOneWidget);
        expect(find.text('9.0 kg'), findsOneWidget);
        // Confirmed Earnings headline displays ONLY confirmed payout (INR 345.00), NOT 545.00
        expect(find.text('Confirmed Earnings'), findsOneWidget);
        expect(find.text('INR 345.00'), findsOneWidget);
        expect(find.text('INR 545.00'), findsNothing);
        expect(
          find.text('Unconfirmed recorded: INR 200.00 (1 pending)'),
          findsOneWidget,
        );
        expect(find.text('CONFIRMED + RECORDED'), findsOneWidget);

        // Material breakdown keeps confirmed vs unconfirmed recorded separate while preserving verified kg
        expect(find.text('Plastic (1 tx)'), findsOneWidget);
        expect(find.text('11.5 kg verified'), findsOneWidget);
        expect(find.text('Confirmed: INR 345.00'), findsOneWidget);
        expect(find.text('Metal (1 tx)'), findsOneWidget);
        expect(find.text('5.0 kg verified'), findsOneWidget);
        expect(
          find.text('Confirmed: INR 0.00 • Unconfirmed recorded: INR 200.00'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Hides CO2e metric when scope is non-household, methodology/factor missing, or calculation unsubstantiated',
      (WidgetTester tester) async {
        Future<void> pumpWithAnalytics(
          Map<String, dynamic> analyticsPayload,
        ) async {
          await _signInHousehold();
          ListingService.instance.setHttpClientForTest(
            MockClient((_) async => http.Response('[]', 200)),
          );
          EcosystemService.instance.setHttpClientForTest(
            MockClient((req) async {
              final path = req.url.path;
              if (path.endsWith('/pickups/transactions')) {
                return http.Response(
                  jsonEncode([
                    {
                      'id': 'tx-c',
                      'pickup_id': 'pk-c',
                      'listing_id': 'lst-c',
                      'material_category': 'Plastic',
                      'verified_weight_kg': 10.0,
                      'rate_per_kg': 25.0,
                      'total_amount_inr': 250.0,
                      'payment_status': 'confirmed',
                    },
                  ]),
                  200,
                );
              }
              if (path.endsWith('/analytics/summary')) {
                return http.Response(jsonEncode(analyticsPayload), 200);
              }
              return http.Response('[]', 200);
            }),
          );

          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: AppTheme.lightTheme,
              home: const HouseholdHistoryScreen(),
            ),
          );
          await tester.pumpAndSettle();
        }

        // 1. Non-household ecosystem scope -> must hide CO2e
        await pumpWithAnalytics({
          'scope': 'ecosystem',
          'total_listings': 10,
          'open_listings': 2,
          'completed_pickups': 5,
          'total_verified_weight_kg': 10.0,
          'total_transaction_amount_inr': 250.0,
          'estimated_co2_saved_kg': 6.5,
          'co2_factor_kg_per_kg': 0.65,
          'co2_methodology_note': 'Global multiplier note',
          'total_vision_scans': 0,
          'total_scrap_dna_passports': 0,
          'verified_recyclers_count': 0,
          'total_recycler_batches': 0,
        });
        expect(find.textContaining('Estimated CO₂e Avoidance'), findsNothing);

        // 2. Missing methodology -> must hide CO2e
        await pumpWithAnalytics({
          'scope': 'user:household',
          'total_listings': 1,
          'open_listings': 0,
          'completed_pickups': 1,
          'total_verified_weight_kg': 10.0,
          'total_transaction_amount_inr': 250.0,
          'estimated_co2_saved_kg': 6.5,
          'co2_factor_kg_per_kg': 0.65,
          'co2_methodology_note': '',
          'total_vision_scans': 0,
          'total_scrap_dna_passports': 0,
          'verified_recyclers_count': 0,
          'total_recycler_batches': 0,
        });
        expect(find.textContaining('Estimated CO₂e Avoidance'), findsNothing);

        // 3. Missing backend co2_factor_kg_per_kg (must NOT fall back to 0.65 default) -> hide CO2e
        await pumpWithAnalytics({
          'scope': 'user:household',
          'total_listings': 1,
          'open_listings': 0,
          'completed_pickups': 1,
          'total_verified_weight_kg': 10.0,
          'total_transaction_amount_inr': 250.0,
          'estimated_co2_saved_kg': 6.5,
          'co2_factor_kg_per_kg': null,
          'co2_methodology_note': 'Valid note present',
          'total_vision_scans': 0,
          'total_scrap_dna_passports': 0,
          'verified_recyclers_count': 0,
          'total_recycler_batches': 0,
        });
        expect(find.textContaining('Estimated CO₂e Avoidance'), findsNothing);

        // 4. Unrelated / mismatched CO2e value (10 kg * 0.65 != 999.0) -> hide CO2e
        await pumpWithAnalytics({
          'scope': 'user:household',
          'total_listings': 1,
          'open_listings': 0,
          'completed_pickups': 1,
          'total_verified_weight_kg': 10.0,
          'total_transaction_amount_inr': 250.0,
          'estimated_co2_saved_kg': 999.0,
          'co2_factor_kg_per_kg': 0.65,
          'co2_methodology_note': '0.65 kg CO2e/kg factor',
          'total_vision_scans': 0,
          'total_scrap_dna_passports': 0,
          'verified_recyclers_count': 0,
          'total_recycler_batches': 0,
        });
        expect(find.textContaining('Estimated CO₂e Avoidance'), findsNothing);

        // 5. Substantiated household calculation -> show CO2e banner
        await pumpWithAnalytics({
          'scope': 'user:household',
          'total_listings': 1,
          'open_listings': 0,
          'completed_pickups': 1,
          'total_verified_weight_kg': 10.0,
          'total_transaction_amount_inr': 250.0,
          'estimated_co2_saved_kg': 6.5,
          'co2_factor_kg_per_kg': 0.65,
          'co2_methodology_note': '0.65 kg CO2e/kg factor',
          'total_vision_scans': 0,
          'total_scrap_dna_passports': 0,
          'verified_recyclers_count': 0,
          'total_recycler_batches': 0,
        });
        expect(
          find.textContaining('Estimated CO₂e Avoidance: 6.50 kg'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Excludes non-recorded non-confirmed statuses from recorded/confirmed totals and labels them honestly on timeline',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _signInHousehold();
        ListingService.instance.setHttpClientForTest(
          MockClient((_) async => http.Response('[]', 200)),
        );
        EcosystemService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/pickups/transactions')) {
              return http.Response(
                jsonEncode([
                  {
                    'id': 'tx-conf',
                    'pickup_id': 'pk-1',
                    'listing_id': 'lst-1',
                    'material_category': 'Plastic',
                    'verified_weight_kg': 10.0,
                    'rate_per_kg': 25.0,
                    'total_amount_inr': 250.0,
                    'payment_status': 'confirmed',
                    'reference_code': 'KS-CONF',
                    'created_at': '2026-12-22T10:00:00Z',
                  },
                  {
                    'id': 'tx-rec',
                    'pickup_id': 'pk-2',
                    'listing_id': 'lst-2',
                    'material_category': 'Paper',
                    'verified_weight_kg': 4.0,
                    'rate_per_kg': 15.0,
                    'total_amount_inr': 60.0,
                    'payment_status': 'recorded',
                    'reference_code': 'KS-REC',
                    'created_at': '2026-12-22T11:00:00Z',
                  },
                  {
                    'id': 'tx-disp',
                    'pickup_id': 'pk-3',
                    'listing_id': 'lst-3',
                    'material_category': 'Metal',
                    'verified_weight_kg': 6.0,
                    'rate_per_kg': 50.0,
                    'total_amount_inr': 300.0,
                    'payment_status': 'disputed',
                    'reference_code': 'KS-DISP',
                    'created_at': '2026-12-22T12:00:00Z',
                  },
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
            home: const HouseholdHistoryScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Verified weight still counts all 3 physically weighed settlements (10 + 4 + 6 = 20.0 kg)
        expect(find.text('20.0 kg'), findsOneWidget);
        // Confirmed Earnings is ONLY 250.00; Unconfirmed recorded is ONLY 60.00 (NOT 360.00!)
        expect(find.text('INR 250.00'), findsOneWidget);
        expect(
          find.textContaining('Unconfirmed recorded: INR 60.00 (1 pending)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Other status: INR 300.00 (1 tx)'),
          findsOneWidget,
        );
        expect(find.textContaining('INR 360.00'), findsNothing);

        // Timeline must label disputed status accurately and NEVER call it Recorded
        expect(find.text('PAYMENT: DISPUTED'), findsOneWidget);
        expect(find.text('INR 300.00 (Status: DISPUTED)'), findsOneWidget);
        expect(find.text('INR 300.00 (Recorded — Unconfirmed)'), findsNothing);

        // Material breakdown separates Metal's disputed amount into Other status
        expect(
          find.text('Confirmed: INR 0.00 • Other status: INR 300.00'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
