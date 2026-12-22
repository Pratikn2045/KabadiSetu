import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/user_model.dart';
import 'package:mobile_app/screens/collector_business/collector_business_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/collector_business_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    CollectorBusinessService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
  });

  Future<void> signInAs(UserRole role) async {
    final authClient = MockClient((req) async {
      return http.Response(
        jsonEncode({
          'access_token': 'tok-test',
          'refresh_token': 'ref-test',
          'user': {
            'id': 'u-${role.name}',
            'full_name': 'Mohan Collector',
            'email': '${role.name}@example.com',
            'role': role.name,
            'city': 'Pune',
          },
        }),
        200,
      );
    });
    AuthService.instance.setHttpClientForTest(authClient);
    await AuthService.instance.signIn(
      emailOrPhone: '${role.name}@example.com',
      password: 'Password123!',
    );
  }

  testWidgets('HomeScreen exposes Collector Business Hub for kabadiwala only',
      (WidgetTester tester) async {
    final ecoClient = MockClient((req) async {
      if (req.url.path.endsWith('/analytics/summary')) {
        return http.Response(
          jsonEncode({
            'scope': 'user:kabadiwala',
            'total_listings': 0,
            'open_listings': 0,
            'completed_pickups': 0,
            'total_verified_weight_kg': 0.0,
            'total_transaction_amount_inr': 0.0,
            'estimated_co2_saved_kg': 0.0,
            'co2_factor_kg_per_kg': 0.65,
            'co2_methodology_note': '',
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
    });
    EcosystemService.instance.setHttpClientForTest(ecoClient);

    await signInAs(UserRole.household);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Collector Business Hub'), findsNothing);

    await signInAs(UserRole.kabadiwala);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Collector Business Hub'), findsOneWidget);
  });

  testWidgets(
      'CollectorBusinessScreen renders dashboard, inventory, ledger, customers, and cashbook',
      (WidgetTester tester) async {
    await signInAs(UserRole.kabadiwala);

    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/collector/business/dashboard')) {
        return http.Response(
          jsonEncode({
            'collected_quantity_kg': '12.500',
            'sold_quantity_kg': '5.000',
            'available_inventory_kg': '7.500',
            'sales_revenue_inr': '175.00',
            'other_income_inr': '25.00',
            'total_revenue_inr': '200.00',
            'purchase_cost_inr': '250.00',
            'operating_expenses_inr': '40.00',
            'total_expenses_inr': '290.00',
            'net_profit_inr': '-90.00',
            'receivable_balance_inr': '50.00',
            'payable_balance_inr': '0.00',
            'contacts_count': 1,
            'inventory_lots_count': 1,
            'ledger_entries_count': 1,
            'cashbook_entries_count': 1,
            'sync_summary': {
              'inventory_lots_created': 0,
              'ledger_entries_created': 0,
              'ledger_entries_updated': 0,
            },
            'inventory_by_material': [
              {
                'material_category': 'Plastic',
                'unit': 'kg',
                'available_quantity': '7.500',
                'initial_quantity': '12.500',
                'lot_count': 1,
              }
            ],
            'expense_by_category': {'transport': '40.00'},
            'recent_transactions': [],
          }),
          200,
        );
      }
      if (path.endsWith('/collector/business/contacts')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'c-1',
              'collector_user_id': 'u-kabadiwala',
              'name': 'Pune Polymer Mandi',
              'contact_type': 'buyer',
              'phone': '+919876543210',
              'is_active': true,
              'transaction_count': 1,
              'total_purchases_amount': '0.00',
              'total_sales_amount': '175.00',
              'receivable_balance': '50.00',
              'payable_balance': '0.00',
              'net_balance': '50.00',
            }
          ]),
          200,
        );
      }
      if (path.endsWith('/collector/business/inventory')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'inv-1',
              'material_category': 'Plastic',
              'unit': 'kg',
              'initial_quantity': '12.500',
              'available_quantity': '7.500',
              'acquisition_source': 'pickup',
              'acquired_at': '2026-12-20T09:00:00Z',
            }
          ]),
          200,
        );
      }
      if (path.endsWith('/collector/business/ledger')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'led-1',
              'entry_type': 'sale',
              'contact_id': 'c-1',
              'contact_name': 'Pune Polymer Mandi',
              'material_category': 'Plastic',
              'quantity': '5.000',
              'unit': 'kg',
              'rate_per_unit': '35.00',
              'total_amount': '175.00',
              'amount_paid': '125.00',
              'balance_due': '50.00',
              'payment_mode': 'upi',
              'entry_date': '2026-12-20',
            }
          ]),
          200,
        );
      }
      if (path.endsWith('/collector/business/cashbook')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'cb-1',
              'kind': 'expense',
              'category': 'transport',
              'amount': '40.00',
              'entry_date': '2026-12-20',
              'description': 'Auto fuel',
            }
          ]),
          200,
        );
      }
      if (path.endsWith('/collector/business/transactions')) {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 200);
    });
    CollectorBusinessService.instance.setHttpClientForTest(mockClient);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const CollectorBusinessScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Verified Livelihood Summary'), findsOneWidget);
    expect(find.text('12.5 kg'), findsOneWidget);
    expect(find.text('INR 175.00'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Plastic (1 lots)'), findsOneWidget);
    expect(find.text('7.5 kg'), findsWidgets);

    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    expect(find.text('7.50 / 12.50 kg'), findsOneWidget);

    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    expect(find.text('SALE • Plastic'), findsOneWidget);
    expect(find.text('Settle Due'), findsOneWidget);

    await tester.tap(find.text('Customers'));
    await tester.pumpAndSettle();
    expect(find.text('Pune Polymer Mandi'), findsOneWidget);
    expect(find.text('Get INR 50.00'), findsOneWidget);

    await tester.tap(find.text('Cashbook'));
    await tester.pumpAndSettle();
    expect(find.text('EXPENSE • transport'), findsOneWidget);
  });
}
