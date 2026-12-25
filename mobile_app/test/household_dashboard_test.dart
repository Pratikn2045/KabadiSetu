import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/auctions/auctions_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/home/household_history_screen.dart';
import 'package:mobile_app/screens/kabadi_ai/kabadi_ai_screen.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/negotiation/negotiation_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/providers/notification_provider.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInHousehold() async {
  SharedPreferences.setMockInitialValues({});
  await AuthService.instance.signOut(notifyServer: false);
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-hh',
            'refresh_token': 'ref-hh',
            'user': {
              'id': 'hh-1',
              'full_name': 'Ananya Household',
              'email': 'ananya@kabadisetu.in',
              'role': 'household',
              'city': 'Pune',
              'area': 'Kothrud',
              'is_active': true,
              'is_verified': true,
            },
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }),
  );
  await AuthService.instance.signIn(
    emailOrPhone: 'ananya@kabadisetu.in',
    password: 'Password123!',
  );
}

void _mockLiveHouseholdApis() {
  EcosystemService.instance.setHttpClientForTest(
    MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/analytics/summary')) {
        return http.Response(
          jsonEncode({
            'scope': 'user:household',
            'total_listings': 3,
            'open_listings': 1,
            'completed_pickups': 4,
            'total_verified_weight_kg': 18.5,
            'total_transaction_amount_inr': 520.0,
            'estimated_co2_saved_kg': 12.0,
            'co2_factor_kg_per_kg': 0.65,
            'co2_methodology_note': '0.65 kg CO2e/kg benchmark factor',
            'total_vision_scans': 2,
            'total_scrap_dna_passports': 1,
            'verified_recyclers_count': 5,
            'total_recycler_batches': 0,
            'recent_activities': [
              {
                'id': 'act-1',
                'kind': 'transaction',
                'title': 'Settlement: Plastic',
                'status': 'recorded',
                'weight_kg': 6.0,
                'amount_inr': 180.0,
                'created_at': '2026-12-20T10:00:00Z',
              },
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/pickups')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'pk-1',
              'listing_id': 'lst-1',
              'household_id': 'hh-1',
              'kabadiwala_id': 'col-1',
              'listing_title': 'Clean PET Bottles',
              'listing_category': 'Plastic',
              'scheduled_window': 'Tomorrow 10 AM',
              'status': 'scheduled',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/offers')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'off-1',
              'listing_id': 'lst-1',
              'kabadiwala_id': 'col-1',
              'kabadiwala_name': 'Ramesh Collector',
              'listing_title': 'Clean PET Bottles',
              'offered_rate_per_kg': 28.0,
              'estimated_total_inr': 280.0,
              'status': 'pending',
            },
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    }),
  );

  ListingService.instance.setHttpClientForTest(
    MockClient((req) async {
      return http.Response(
        jsonEncode([
          {
            'id': 'lst-1',
            'household_id': 'hh-1',
            'title': 'Clean PET Bottles',
            'category': 'Plastic',
            'estimated_weight_kg': 10.0,
            'status': 'open',
          },
        ]),
        200,
      );
    }),
  );

  NotificationService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/unread-count')) {
        return http.Response(jsonEncode({'unread_count': 2}), 200);
      }
      if (req.url.path.endsWith('/notifications')) {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'notif-1',
                'user_id': 'hh-1',
                'event_type': 'offer.submitted',
                'title': 'New Collector Offer Received',
                'body': 'Ramesh Collector offered INR 28.00/kg for Clean PET Bottles',
                'category': 'offer',
                'resource_type': 'pickup_offer',
                'resource_id': 'off-1',
                'priority': 'normal',
                'is_read': false,
                'created_at': '2026-12-25T09:00:00Z',
              },
              {
                'id': 'notif-2',
                'user_id': 'hh-1',
                'event_type': 'pickup.scheduled',
                'title': 'Pickup Scheduled',
                'body': 'Tomorrow 10 AM window confirmed.',
                'category': 'pickup',
                'resource_type': 'pickup_request',
                'resource_id': 'pk-1',
                'priority': 'normal',
                'is_read': false,
                'created_at': '2026-12-25T09:30:00Z',
              },
            ],
            'unread_count': 2,
            'total': 2,
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }),
  );
}

void main() {
  tearDown(() async {
    NotificationProvider.instance.clearSession();
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    NotificationService.instance.resetHttpClientForTest();
  });

  group('Household Dashboard Chunk 1: Responsive & Live Data Tests', () {
    for (final size in const [
      Size(390, 844),
      Size(768, 1024),
      Size(1440, 900),
      Size(1920, 1080),
    ]) {
      testWidgets(
        'Renders live Household metrics, offers, pickups & excludes worker/collector tools at ${size.width.toInt()}px',
        (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await _signInHousehold();
          _mockLiveHouseholdApis();

          await tester.pumpWidget(
            MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
          );
          await tester.pumpAndSettle();

          expect(find.text('Ananya Household'), findsWidgets);
          expect(find.text('Kothrud, Pune'), findsOneWidget);
          expect(find.text('18.5 kg'), findsOneWidget);
          expect(find.text('12.0 kg'), findsOneWidget);
          expect(find.text('INR 520.00 settled payouts'), findsOneWidget);
          expect(find.text('Ramesh Collector • INR 28.00/kg'), findsOneWidget);
          expect(find.text('Status: SCHEDULED'), findsOneWidget);
          expect(find.textContaining('Settlement: Plastic'), findsOneWidget);

          // Must preserve Household scope (no Collector/Worker-only widgets)
          expect(find.text('Collector Business Hub'), findsNothing);
          expect(find.text('Collective Scrap Pooling'), findsNothing);
          expect(find.text('Worker Training & Welfare'), findsNothing);

          // Adaptive navigation verification
          if (size.width <= 600) {
            expect(find.byType(NavigationBar), findsOneWidget);
          } else if (size.width <= 1024) {
            expect(find.byType(NavigationRail), findsOneWidget);
          } else {
            expect(find.text('WORKSPACES'), findsOneWidget);
          }

          // Open persistent notifications centre
          await tester.tap(find.byTooltip('Household Notifications'));
          await tester.pumpAndSettle();
          expect(find.text('Notifications'), findsOneWidget);
          expect(find.text('New Collector Offer Received'), findsOneWidget);
          expect(find.text('Pickup Scheduled'), findsOneWidget);

          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'Shows honest error retry and guest state without fake metrics',
      (WidgetTester tester) async {
        // 1. Guest mode: 0 metrics + guest notice
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Guest Preview: Metrics stay at zero'),
          findsOneWidget,
        );
        expect(find.text('0.0 kg'), findsWidgets);

        // 2. Authenticated error mode: surfaces error banner & Retry
        await _signInHousehold();
        EcosystemService.instance.setHttpClientForTest(
          MockClient(
            (_) async => http.Response('{"detail":"DB timeout"}', 503),
          ),
        );
        ListingService.instance.setHttpClientForTest(
          MockClient((_) async => http.Response('[]', 200)),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HomeScreen(key: ValueKey('authed_error_home')),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Unable to sync latest household stats'),
          findsOneWidget,
        );
        expect(find.text('Retry'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'All Household Dashboard actions and activity links navigate to expected screens',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _signInHousehold();
        _mockLiveHouseholdApis();

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
        );
        await tester.pumpAndSettle();

        Future<void> verifyPushedScreen(
          Finder trigger,
          Type expectedType,
        ) async {
          final target = trigger.first;
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
          expect(find.byType(expectedType), findsOneWidget);
          final backBtn = find.byType(BackButton);
          if (backBtn.evaluate().isNotEmpty) {
            await tester.tap(backBtn.first);
          } else {
            Navigator.of(tester.element(find.byType(expectedType))).pop();
          }
          await tester.pumpAndSettle();
        }

        await verifyPushedScreen(find.text('Estimate Price'), ValuationScreen);
        await verifyPushedScreen(
          find.text('Smart Negotiation'),
          NegotiationScreen,
        );
        await verifyPushedScreen(
          find.text('Waste Listings'),
          WasteListingsScreen,
        );
        await verifyPushedScreen(
          find.text('Pickups & Settlements'),
          PickupsScreen,
        );
        await verifyPushedScreen(find.text('Scrap Auctions'), AuctionsScreen);
        await verifyPushedScreen(
          find.text('ScrapDNA Passport'),
          ScrapDnaScreen,
        );
        await verifyPushedScreen(
          find.text('Recycling History & Impact'),
          HouseholdHistoryScreen,
        );
        await verifyPushedScreen(
          find.textContaining('Settlement: Plastic'),
          PickupsScreen,
        );

        // Global Floating Kabadi AI opens expandable chat panel & launches KabadiAIScreen
        final floatingLauncher = find.text('Kabadi AI');
        expect(floatingLauncher, findsOneWidget);
        await tester.tap(floatingLauncher);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Open Full Chat & Voice'));
        await tester.pumpAndSettle();
        expect(find.byType(KabadiAIScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Tab switches: Scan Waste (1), Find Recyclers (2), Account (3)
        await tester.ensureVisible(find.text('Scan Waste'));
        await tester.tap(find.text('Scan Waste'));
        await tester.pumpAndSettle();
        expect(find.text('Home'), findsWidgets);

        await tester.tap(find.text('Home').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Find Recyclers'));
        await tester.tap(find.text('Find Recyclers'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Home').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Manage Account & Profile'));
        await tester.tap(find.text('Manage Account & Profile'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AuctionsScreen enforces guest prompt and RecyclersScreen / WasteListingsScreen cross-link cleanly',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const AuctionsScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sign In to Access Scrap Auctions'), findsOneWidget);

        await _signInHousehold();
        _mockLiveHouseholdApis();
        EcosystemService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/recyclers')) {
              return http.Response(
                jsonEncode([
                  {
                    'id': 'rec-1',
                    'user_id': 'u-rec-1',
                    'facility_name': 'GreenCycle Pune',
                    'city': 'Pune',
                    'area': 'Kothrud',
                    'accepted_categories': ['Metal', 'Plastic'],
                    'is_verified': true,
                    'doorstep_pickup': true,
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
            home: const RecyclersScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('GreenCycle Pune'), findsOneWidget);
        expect(find.text('Post Scrap Listing'), findsOneWidget);
        await tester.tap(find.text('Post Scrap Listing'));
        await tester.pumpAndSettle();
        expect(find.byType(WasteListingsScreen), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );
  });
}
