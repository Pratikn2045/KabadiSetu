import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/screens/admin/admin_dashboard_screen.dart';
import 'package:mobile_app/screens/auth/login_screen.dart';
import 'package:mobile_app/screens/collector_business/collector_business_screen.dart';
import 'package:mobile_app/screens/collector_pooling/collector_pooling_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/kabadi_ai/kabadi_ai_screen.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/profile/profile_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/screens/scan/scan_screen.dart';
import 'package:mobile_app/screens/scrap_dna/scrap_dna_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/collector_business_service.dart';
import 'package:mobile_app/services/collector_pooling_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

const List<Size> _auditViewports = [
  Size(360, 740),
  Size(390, 844),
  Size(600, 900),
  Size(768, 1024),
  Size(1024, 768),
  Size(1280, 800),
  Size(1440, 900),
  Size(1920, 1080),
];

Future<void> _signInMockUser(String role, String name) async {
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
              'area': 'Swargate',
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
    emailOrPhone: '$role@kabadisetu.in',
    password: 'Password123!',
  );
}

void _setupMockServices() {
  EcosystemService.instance.setHttpClientForTest(
    MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/analytics/summary')) {
        return http.Response(
          jsonEncode({
            'scope': 'platform',
            'total_listings': 12,
            'open_listings': 4,
            'completed_pickups': 7,
            'total_verified_weight_kg': 142.5,
            'estimated_co2_saved_kg': 256.5,
            'total_transaction_amount_inr': 4200.0,
            'verified_recyclers_count': 3,
            'total_scrap_dna_passports': 5,
          }),
          200,
        );
      }
      if (path.endsWith('/recyclers')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'rec-1',
              'facility_name': 'Sahyadri Polymers',
              'city': 'Pune',
              'area': 'Bhosari MIDC',
              'accepted_materials': ['plastic', 'paper'],
              'is_verified': true,
            },
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    }),
  );

  CollectorBusinessService.instance.setHttpClientForTest(
    MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/dashboard')) {
        return http.Response(
          jsonEncode({
            'collected_quantity_kg': '120.000',
            'sold_quantity_kg': '80.000',
            'available_inventory_kg': '40.000',
            'sales_revenue_inr': '2400.00',
            'purchase_cost_inr': '1400.00',
            'operating_expenses_inr': '150.00',
            'other_income_inr': '0.00',
            'receivable_balance_inr': '300.00',
            'payable_balance_inr': '0.00',
            'net_profit_inr': '850.00',
            'inventory_by_material': [
              {
                'material_category': 'plastic',
                'unit': 'kg',
                'available_quantity': '40.000',
                'initial_quantity': '120.000',
                'lot_count': 2,
              },
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/inventory')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'lot-1',
              'material_category': 'plastic',
              'unit': 'kg',
              'initial_quantity': '50.000',
              'available_quantity': '40.000',
              'acquisition_source': 'pickup',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/ledger')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'led-1',
              'entry_type': 'sale',
              'material_category': 'plastic',
              'quantity': '10.000',
              'unit': 'kg',
              'rate_per_unit': '30.00',
              'total_amount': '300.00',
              'amount_paid': '200.00',
              'balance_due': '100.00',
              'payment_mode': 'upi',
              'entry_date': '2026-12-20',
              'contact_name': 'Pune Mandi',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/contacts')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'ct-1',
              'name': 'Pune Mandi',
              'contact_type': 'buyer',
              'phone': '+919876543210',
              'city': 'Pune',
              'area': 'Bhosari',
              'transaction_count': 4,
              'receivable_balance': '100.00',
              'payable_balance': '0.00',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/cashbook')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'cb-1',
              'kind': 'expense',
              'category': 'transport',
              'amount': '50.00',
              'entry_date': '2026-12-20',
              'description': 'Tempo fuel',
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
      final path = req.url.path;
      if (path.endsWith('/matches/pools')) {
        return http.Response(
          jsonEncode({
            'collector_user_id': 'user-kabadiwala',
            'geolocation_available': false,
            'distance_note': 'Geolocation unavailable.',
            'recommendations': [],
          }),
          200,
        );
      }
      if (path.endsWith('/recommendations')) {
        return http.Response(
          jsonEncode({
            'pool_id': 'pool-1',
            'material_category': 'plastic',
            'unit': 'kg',
            'remaining_to_target': '5.000',
            'geolocation_available': false,
            'distance_note': 'Geolocation unavailable.',
            'recommendations': [],
          }),
          200,
        );
      }
      if (path.endsWith('/groups')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'grp-1',
              'name': 'Pune Plastic Collective',
              'leader_user_id': 'user-kabadiwala',
              'leader_name': 'Kabadi One',
              'city': 'Pune',
              'area': 'Swargate',
              'primary_material': 'plastic',
              'is_active': true,
              'active_member_count': 3,
              'active_pool_count': 1,
              'my_membership_status': 'active',
              'my_member_role': 'leader',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/pools')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'pool-1',
              'group_id': 'grp-1',
              'group_name': 'Pune Plastic Collective',
              'created_by_user_id': 'user-kabadiwala',
              'created_by_name': 'Kabadi One',
              'title': '15kg Tri-Collector PET',
              'material_category': 'plastic',
              'accepted_quality': 'clean',
              'unit': 'kg',
              'target_quantity': '20.000',
              'min_threshold_quantity': '15.000',
              'status': 'completed',
              'completed_quantity': '15.000',
              'total_committed_quantity': '15.000',
              'contributor_count': 3,
              'threshold_met': true,
              'all_contributors_approved_for_commit': true,
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/pools/pool-1')) {
        return http.Response(
          jsonEncode({
            'id': 'pool-1',
            'group_id': 'grp-1',
            'group_name': 'Pune Plastic Collective',
            'created_by_user_id': 'user-kabadiwala',
            'created_by_name': 'Kabadi One',
            'title': '15kg Tri-Collector PET',
            'material_category': 'plastic',
            'accepted_quality': 'clean',
            'unit': 'kg',
            'target_quantity': '20.000',
            'min_threshold_quantity': '15.000',
            'status': 'completed',
            'completed_quantity': '15.000',
            'total_committed_quantity': '15.000',
            'contributor_count': 3,
            'threshold_met': true,
            'all_contributors_approved_for_commit': true,
            'inventory_breakdown': {
              'pool_id': 'pool-1',
              'target_quantity': '20.000',
              'min_threshold_quantity': '15.000',
              'completed_quantity': '15.000',
              'total_committed_quantity': '15.000',
              'remaining_to_target': '5.000',
              'threshold_met': true,
              'all_contributors_approved_for_commit': true,
              'material_breakdown': [],
              'contributor_attribution': [
                {
                  'collector_user_id': 'user-kabadiwala',
                  'collector_name': 'Kabadi One',
                  'active_quantity': '0.000',
                  'completed_quantity': '5.000',
                  'committed_quantity': '5.000',
                  'share_percentage': '33.33',
                  'all_active_approved_for_commit': true,
                  'latest_approved_at': '2026-12-20T12:00:00Z',
                },
              ],
            },
            'contributions': [],
            'lifecycle_events': [],
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    }),
  );
}

Future<void> _pumpWithViewport(
  WidgetTester tester,
  Size size,
  Widget child, {
  Future<void> Function()? verify,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  final errors = <FlutterErrorDetails>[];
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    errors.add(details);
  };
  try {
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pumpAndSettle();
    if (verify != null) {
      await verify();
      await tester.pumpAndSettle();
    }
    expect(
      errors.where((e) => e.exceptionAsString().contains('overflowed')),
      isEmpty,
      reason: 'Overflow detected at viewport ${size.width}x${size.height}: '
          '${errors.map((e) => e.exceptionAsString()).join('\n')}',
    );
  } finally {
    FlutterError.onError = prevOnError;
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }
}

void main() {
  tearDown(() async {
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    CollectorBusinessService.instance.resetHttpClientForTest();
    CollectorPoolingService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets('HomeScreen adaptive shell switches across Mobile, Tablet, and Desktop viewports',
      (tester) async {
    _setupMockServices();
    await _signInMockUser('kabadiwala', 'Kabadi One');

    // Mobile (390px) -> NavigationBar
    await _pumpWithViewport(
      tester,
      const Size(390, 844),
      const HomeScreen(),
      verify: () async {
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
      },
    );

    // Tablet (768px) -> NavigationRail
    await _pumpWithViewport(
      tester,
      const Size(768, 1024),
      const HomeScreen(),
      verify: () async {
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
      },
    );

    // Desktop (1440px) -> Collapsible Left Sidebar with Workspaces + Top Bar
    await _pumpWithViewport(
      tester,
      const Size(1440, 900),
      const HomeScreen(),
      verify: () async {
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.text('WORKSPACES'), findsOneWidget);
        expect(find.text('Kabadi One'), findsWidgets);

        await tester.tap(find.byTooltip('Collapse sidebar'));
        await tester.pumpAndSettle();
        expect(find.text('WORKSPACES'), findsNothing);
      },
    );
  });

  testWidgets('All 8 required viewports render key screens with zero overflow',
      (tester) async {
    _setupMockServices();
    await _signInMockUser('kabadiwala', 'Kabadi One');

    for (final size in _auditViewports) {
      await _pumpWithViewport(tester, size, const LoginScreen());
      await _pumpWithViewport(tester, size, const HomeScreen());
      await _pumpWithViewport(tester, size, const CollectorBusinessScreen());
      await _pumpWithViewport(tester, size, const CollectorPoolingScreen());
      await _pumpWithViewport(tester, size, const RecyclersScreen());
      await _pumpWithViewport(tester, size, const ScrapDnaScreen());
      await _pumpWithViewport(tester, size, const ScanScreen());
      await _pumpWithViewport(tester, size, const KabadiAIScreen());
      await _pumpWithViewport(tester, size, const ValuationScreen());
      await _pumpWithViewport(tester, size, const PickupsScreen());
      await _pumpWithViewport(tester, size, const WasteListingsScreen());
      await _pumpWithViewport(tester, size, const ProfileScreen());
    }

    await _signInMockUser('admin', 'Admin User');
    await _pumpWithViewport(
      tester,
      const Size(390, 844),
      const AdminDashboardScreen(),
    );
    await _pumpWithViewport(
      tester,
      const Size(1440, 900),
      const AdminDashboardScreen(),
    );
  });

  testWidgets(
      'CollectorBusinessScreen uses compact cards on 390px and DataTable on 1440px',
      (tester) async {
    _setupMockServices();
    await _signInMockUser('kabadiwala', 'Kabadi One');

    // Mobile 390px
    await _pumpWithViewport(
      tester,
      const Size(390, 844),
      CollectorBusinessScreen(key: UniqueKey()),
      verify: () async {
        await tester.ensureVisible(find.text('Ledger'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ledger'));
        await tester.pumpAndSettle();
        expect(find.byType(DataTable), findsNothing);
        expect(find.text('SALE • plastic'), findsOneWidget);
      },
    );

    // Desktop 1440px, 1665px (reported Chrome width), and 1920px -> ~1352px content & DataTables
    for (final desktopSize in const [
      Size(1440, 900),
      Size(1665, 960),
      Size(1920, 1080),
    ]) {
      await _pumpWithViewport(
        tester,
        desktopSize,
        CollectorBusinessScreen(key: UniqueKey()),
        verify: () async {
          expect(find.text('Collector Business Overview'), findsOneWidget);
          final summaryWidth = tester
              .getSize(find.text('Verified Livelihood Summary').hitTestable())
              .width;
          expect(summaryWidth, greaterThan(0));

          for (final tabLabel in const [
            'Inventory',
            'Ledger',
            'Customers',
            'Cashbook',
          ]) {
            await tester.tap(find.text(tabLabel));
            await tester.pumpAndSettle();
            expect(find.byType(DataTable), findsOneWidget);
            final cardWidth =
                tester.getSize(find.byType(DesktopDataTableCard)).width;
            final tableWidth = tester.getSize(find.byType(DataTable)).width;
            expect(
              cardWidth,
              greaterThanOrEqualTo(1320),
              reason:
                  '$tabLabel container at ${desktopSize.width}px should fill ~1350px instead of 910px',
            );
            expect(
              cardWidth,
              lessThanOrEqualTo(1400),
              reason:
                  '$tabLabel container at ${desktopSize.width}px should keep comfortable outer margins',
            );
            expect(
              tableWidth,
              lessThanOrEqualTo(1380),
              reason:
                  '$tabLabel DataTable should fit cleanly without horizontal overflow scrolling',
            );
          }
        },
      );
    }

    // Tablet 768px & 1024px remain appropriately constrained without DataTable overflow
    for (final tabletSize in const [Size(768, 1024), Size(1024, 768)]) {
      await _pumpWithViewport(
        tester,
        tabletSize,
        CollectorBusinessScreen(key: UniqueKey()),
        verify: () async {
          for (final tabLabel in const [
            'Inventory',
            'Ledger',
            'Customers',
            'Cashbook',
          ]) {
            await tester.tap(find.text(tabLabel));
            await tester.pumpAndSettle();
            expect(find.byType(DataTable), findsNothing);
          }
        },
      );
    }
  });

  testWidgets('CollectorPoolingScreen shows desktop split-panel at 1440px',
      (tester) async {
    _setupMockServices();
    await _signInMockUser('kabadiwala', 'Kabadi One');

    await _pumpWithViewport(
      tester,
      const Size(1440, 900),
      const CollectorPoolingScreen(),
      verify: () async {
        await tester.tap(find.text('Pools'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Select a scrap pool to inspect'),
          findsOneWidget,
        );

        await tester.tap(find.text('15kg Tri-Collector PET'));
        await tester.pumpAndSettle();
        expect(
          find.text('Contributor Attribution & Ownership Share'),
          findsOneWidget,
        );
        expect(find.text('COMPLETED • APPROVED'), findsOneWidget);
      },
    );
  });
}
