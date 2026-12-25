import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/core/theme/app_typography.dart';
import 'package:mobile_app/screens/home/admin_dashboard_view.dart';
import 'package:mobile_app/screens/home/collector_dashboard_view.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/home/household_dashboard_view.dart';
import 'package:mobile_app/screens/home/recycler_dashboard_view.dart';
import 'package:mobile_app/services/auction_service.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/collector_business_service.dart';
import 'package:mobile_app/services/collector_pooling_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/worker_welfare_service.dart';
import 'package:mobile_app/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInRole({
  required String id,
  required String fullName,
  required String email,
  required String role,
}) async {
  SharedPreferences.setMockInitialValues({});
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-$role',
            'refresh_token': 'ref-$role',
            'user': {
              'id': id,
              'full_name': fullName,
              'email': email,
              'role': role,
              'city': 'Pune',
              'area': 'Kothrud',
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
    emailOrPhone: email,
    password: 'Password123!',
  );
}

void _configureMockApis() {
  EcosystemService.instance.setHttpClientForTest(
    MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/analytics/summary')) {
        return http.Response(
          jsonEncode({
            'scope': 'user',
            'total_listings': 3,
            'open_listings': 1,
            'completed_pickups': 2,
            'total_verified_weight_kg': 22.5,
            'total_transaction_amount_inr': 640.0,
            'estimated_co2_saved_kg': 14.0,
            'total_scrap_dna_passports': 1,
            'verified_recyclers_count': 2,
            'recent_activities': [
              {
                'kind': 'transaction',
                'title': 'Settlement: Plastic Batch',
                'status': 'confirmed',
                'weight_kg': 12.5,
                'amount_inr': 350.0,
              },
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/recyclers/me')) {
        return http.Response(
          jsonEncode({
            'id': 'rec-1',
            'user_id': 'u-recycler',
            'facility_name': 'EcoMill Plant',
            'city': 'Pune',
            'area': 'Bhosari',
            'accepted_categories': ['plastic', 'paper'],
            'doorstep_pickup': true,
            'is_verified': true,
          }),
          200,
        );
      }
      if (path.endsWith('/recyclers')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'rec-2',
              'user_id': 'u-rec-2',
              'facility_name': 'GreenCycle Facility',
              'city': 'Pune',
              'accepted_categories': ['plastic'],
              'doorstep_pickup': true,
              'is_verified': false,
              'verification_status': 'submitted',
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/recyclers/batches') ||
          path.endsWith('/pickups') ||
          path.endsWith('/offers') ||
          path.endsWith('/admin/users') ||
          path.endsWith('/admin/audit-logs')) {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 200);
    }),
  );

  ListingService.instance.setHttpClientForTest(
    MockClient((_) async => http.Response('[]', 200)),
  );

  CollectorBusinessService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/collector/business/dashboard')) {
        return http.Response(
          jsonEncode({
            'available_inventory_kg': 45.0,
            'collected_quantity_kg': 90.0,
            'sold_quantity_kg': 45.0,
            'sales_revenue_inr': 1850.0,
            'purchase_cost_inr': 900.0,
            'operating_expenses_inr': 120.0,
            'receivable_balance_inr': 300.0,
            'payable_balance_inr': 0.0,
            'net_profit_inr': 830.0,
            'inventory_lots_count': 2,
            'inventory_by_material': [],
            'recent_transactions': [],
          }),
          200,
        );
      }
      return http.Response('[]', 200);
    }),
  );

  CollectorPoolingService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/collector/pooling/my-matches')) {
        return http.Response(
          jsonEncode({
            'distance_note': 'Sorted by city & material compatibility.',
            'recommendations': [],
          }),
          200,
        );
      }
      return http.Response('[]', 200);
    }),
  );

  AuctionService.instance.setHttpClientForTest(
    MockClient((_) async => http.Response('[]', 200)),
  );

  WorkerWelfareService.instance.setHttpClientForTest(
    MockClient((_) async => http.Response('{}', 200)),
  );
}

double _effectiveFontSize(WidgetTester tester, Finder finder) {
  final widget = tester.widget<Text>(finder.first);
  if (widget.style?.fontSize != null) {
    return widget.style!.fontSize!;
  }
  final ctx = tester.element(finder.first);
  return DefaultTextStyle.of(ctx).style.fontSize ?? 0.0;
}

void main() {
  tearDown(() async {
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    CollectorBusinessService.instance.resetHttpClientForTest();
    CollectorPoolingService.instance.resetHttpClientForTest();
    AuctionService.instance.resetHttpClientForTest();
    WorkerWelfareService.instance.resetHttpClientForTest();
    AuthService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  test('AppTypography meets all >=1200px desktop targets and preserves mobile scale', () {
    for (final width in [1280.0, 1366.0, 1440.0, 1920.0]) {
      final t = AppTypography.fromWidth(width);
      expect(t.mainHeading, inInclusiveRange(32.0, 36.0));
      expect(t.sectionHeading, inInclusiveRange(24.0, 26.0));
      expect(t.cardHeading, inInclusiveRange(19.0, 21.0));
      expect(t.body, inInclusiveRange(17.0, 18.0));
      expect(t.tableHeader, inInclusiveRange(15.0, 16.0));
      expect(t.tableBody, inInclusiveRange(15.0, 16.0));
      expect(t.secondary, inInclusiveRange(15.0, 16.0));
      expect(t.formLabel, equals(16.0));
      expect(t.inputText, inInclusiveRange(16.0, 18.0));
      expect(t.statusChip, inInclusiveRange(13.0, 14.0));
      expect(t.navLabel, inInclusiveRange(15.0, 16.0));
      expect(t.buttonText, inInclusiveRange(15.0, 16.0));

      final theme = AppTheme.themeForWidth(width);
      expect(
        theme.dataTableTheme.headingTextStyle?.fontSize,
        inInclusiveRange(15.0, 16.0),
      );
      expect(
        theme.dataTableTheme.dataTextStyle?.fontSize,
        inInclusiveRange(15.0, 16.0),
      );
      expect(theme.inputDecorationTheme.labelStyle?.fontSize, equals(16.0));
      expect(theme.chipTheme.labelStyle?.fontSize, inInclusiveRange(13.0, 14.0));
    }

    final mobile = AppTypography.fromWidth(390.0);
    expect(mobile.mainHeading, equals(22.0));
    expect(mobile.body, equals(14.5));
    expect(mobile.secondary, equals(13.0));
  });

  group('All 4 dashboards meet desktop typography >=1200px without overflow', () {
    const desktopViewports = [
      Size(1280, 800),
      Size(1366, 768),
      Size(1440, 900),
      Size(1920, 1080),
    ];

    testWidgets(
      'Household dashboard desktop headings, section titles, cards, nav, and buttons scale across 1280..1920px',
      (WidgetTester tester) async {
        for (final size in desktopViewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await _signInRole(
            id: 'u-house',
            fullName: 'Ananya Household',
            email: 'ananya@kabadisetu.in',
            role: 'household',
          );
          _configureMockApis();

          await tester.pumpWidget(
            MaterialApp(theme: AppTheme.lightTheme, home: HomeScreen(key: UniqueKey())),
          );
          await tester.pumpAndSettle();

          final householdFinder = find.byType(HouseholdDashboardView);
          expect(
            _effectiveFontSize(
              tester,
              find.descendant(
                of: householdFinder,
                matching: find.text('Ananya Household'),
              ),
            ),
            inInclusiveRange(32.0, 36.0),
          );
          expect(
            _effectiveFontSize(
              tester,
              find.descendant(
                of: householdFinder,
                matching: find.text('Quick Actions'),
              ),
            ),
            inInclusiveRange(24.0, 26.0),
          );
          expect(
            _effectiveFontSize(
              tester,
              find.descendant(
                of: householdFinder,
                matching: find.text('My Eco Impact'),
              ),
            ),
            inInclusiveRange(19.0, 21.0),
          );
          expect(
            _effectiveFontSize(
              tester,
              find.descendant(
                of: householdFinder,
                matching: find.text('Waste Listings'),
              ),
            ),
            inInclusiveRange(17.0, 18.0),
          );
          expect(
            _effectiveFontSize(
              tester,
              find.text('Post scrap bundles, inspect offers & manage drafts'),
            ),
            inInclusiveRange(15.0, 16.0),
          );
          expect(
            _effectiveFontSize(tester, find.text('Live Analytics')),
            inInclusiveRange(13.0, 14.0),
          );
          expect(
            _effectiveFontSize(tester, find.text('Home').first),
            inInclusiveRange(15.0, 16.0),
          );
          expect(
            _effectiveFontSize(tester, find.text('Post Listing')),
            inInclusiveRange(15.0, 16.0),
          );
          expect(tester.takeException(), isNull);

          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }
      },
    );

    testWidgets(
      'Collector, Recycler, and Admin dashboards render desktop typography across 1280x800 and 1440x900 without overflow',
      (WidgetTester tester) async {
        final cases = [
          (
            id: 'u-col',
            name: 'Suresh Collector',
            email: 'suresh@kabadisetu.in',
            role: 'kabadiwala',
            viewType: CollectorDashboardView,
            heading: 'Suresh Collector',
            card: 'Assigned & Active Pickups',
          ),
          (
            id: 'u-rec',
            name: 'EcoMill Owner',
            email: 'ecomill@kabadisetu.in',
            role: 'recycler',
            viewType: RecyclerDashboardView,
            heading: 'EcoMill Plant',
            card: 'Open Scrap Auctions',
          ),
          (
            id: 'u-adm',
            name: 'Platform Admin',
            email: 'admin@kabadisetu.in',
            role: 'admin',
            viewType: AdminDashboardView,
            heading: 'Admin Command Center • Platform Admin',
            card: 'Recent Security & Governance Audits',
          ),
        ];

        for (final size in const [Size(1280, 800), Size(1440, 900)]) {
          for (final c in cases) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;

            await _signInRole(
              id: c.id,
              fullName: c.name,
              email: c.email,
              role: c.role,
            );
            _configureMockApis();

            await tester.pumpWidget(
              MaterialApp(theme: AppTheme.lightTheme, home: HomeScreen(key: UniqueKey())),
            );
            await tester.pumpAndSettle();

            final viewFinder = find.byType(c.viewType);
            expect(
              _effectiveFontSize(
                tester,
                find.descendant(
                  of: viewFinder,
                  matching: find.textContaining(c.heading),
                ),
              ),
              inInclusiveRange(32.0, 36.0),
            );
            expect(
              _effectiveFontSize(
                tester,
                find.descendant(
                  of: viewFinder,
                  matching: find.text(c.card),
                ),
              ),
              inInclusiveRange(19.0, 21.0),
            );
            expect(tester.takeException(), isNull);

            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          }
        }
      },
    );

    testWidgets(
      'Desktop DataTable, Form Input, and ResponsiveDialog apply target typography >=1200px and compact mobile 390px',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: ResponsivePageContainer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Material Weight (kg)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    const DesktopDataTableCard(
                      columns: [
                        DataColumn(label: Text('Material')),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: [
                        DataRow(
                          cells: [
                            DataCell(Text('PET Plastic')),
                            DataCell(Text('Verified')),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.style.fontSize, inInclusiveRange(16.0, 18.0));
        final tableHeaderCtx = tester.element(find.text('Material'));
        expect(
          DefaultTextStyle.of(tableHeaderCtx).style.fontSize,
          inInclusiveRange(15.0, 16.0),
        );
        final tableCellCtx = tester.element(find.text('PET Plastic'));
        expect(
          DefaultTextStyle.of(tableCellCtx).style.fontSize,
          inInclusiveRange(15.0, 16.0),
        );

        // Mobile preserves compact sizing and avoids overflow
        tester.view.physicalSize = const Size(390, 844);
        await _signInRole(
          id: 'u-house-m',
          fullName: 'Asha Mobile',
          email: 'asha@kabadisetu.in',
          role: 'household',
        );
        _configureMockApis();
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: HomeScreen(key: UniqueKey())),
        );
        await tester.pumpAndSettle();

        expect(
          _effectiveFontSize(tester, find.text('Asha Mobile').last),
          equals(22.0),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
