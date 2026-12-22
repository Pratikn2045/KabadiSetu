import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/admin/admin_dashboard_screen.dart';
import 'package:mobile_app/screens/auth/login_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/worker_welfare_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    WorkerWelfareService.instance.resetHttpClientForTest();
  });

  testWidgets('Admin login routes directly to AdminDashboardScreen and registration never offers Admin role',
      (WidgetTester tester) async {
    AuthService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/auth/login')) {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-admin-1',
              'refresh_token': 'ref-admin-1',
              'token_type': 'bearer',
              'expires_in': 1800,
              'user': {
                'id': 'adm-boot-1',
                'full_name': 'Initial Admin',
                'email': 'admin.ops@kabadisetu.in',
                'role': 'admin',
                'is_active': true,
                'is_verified': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      }),
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/analytics/summary')) {
          return http.Response(
            jsonEncode({
              'scope': 'global',
              'total_listings': 10,
              'open_listings': 4,
              'completed_pickups': 6,
              'total_verified_weight_kg': 120.0,
              'total_transaction_amount_inr': 3200.0,
              'estimated_co2_saved_kg': 180.0,
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/admin/users') ||
            req.url.path.endsWith('/recyclers') ||
            req.url.path.endsWith('/valuation/rates') ||
            req.url.path.endsWith('/admin/listings') ||
            req.url.path.endsWith('/admin/transactions') ||
            req.url.path.endsWith('/pickups') ||
            req.url.path.endsWith('/admin/audit-logs')) {
          return http.Response('[]', 200);
        }
        return http.Response('[]', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Switch briefly to Register tab to verify Admin role is NOT offered publicly
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('Admin'), findsNothing);

    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'admin.ops@kabadisetu.in');
    await tester.enterText(fields.at(1), 'StrongAdminPass!99');
    await tester.ensureVisible(find.text('Sign In').last);
    await tester.tap(find.text('Sign In').last);
    await tester.pumpAndSettle();

    expect(find.byType(AdminDashboardScreen), findsOneWidget);
    expect(find.text('Admin Governance Workspace'), findsOneWidget);
    expect(find.text('Worker Programme'), findsOneWidget);
  });
}
