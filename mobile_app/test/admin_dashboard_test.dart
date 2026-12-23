import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/worker_welfare_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInAdmin() async {
  SharedPreferences.setMockInitialValues({});
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-adm',
            'refresh_token': 'ref-adm',
            'user': {
              'id': 'adm-1',
              'full_name': 'Platform Admin',
              'email': 'admin@kabadisetu.in',
              'role': 'admin',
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
    emailOrPhone: 'admin@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  tearDown(() async {
    EcosystemService.instance.resetHttpClientForTest();
    WorkerWelfareService.instance.resetHttpClientForTest();
    AuthService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets(
    'AdminDashboardView renders global KPIs, pending recycler verification action, audit logs, and responsive viewports',
    (WidgetTester tester) async {
      await _signInAdmin();

      var verifiedCalls = 0;

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/analytics/summary')) {
            return http.Response(
              jsonEncode({
                'scope': 'global',
                'total_listings': 42,
                'open_listings': 11,
                'completed_pickups': 29,
                'total_verified_weight_kg': 640.5,
                'total_transaction_amount_inr': 19500.0,
                'estimated_co2_saved_kg': 416.3,
                'total_scrap_dna_passports': 22,
                'verified_recyclers_count': 3,
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/admin/users')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'u-1',
                  'full_name': 'Asha Household',
                  'email': 'asha@kabadisetu.in',
                  'role': 'household',
                  'is_verified': true,
                  'is_active': true,
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/recyclers')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'rec-pending-1',
                  'user_id': 'u-rec-p',
                  'facility_name': 'Sahyadri Metal Recyclers',
                  'city': 'Pune',
                  'accepted_categories': ['metal', 'ewaste'],
                  'is_verified': verifiedCalls > 0,
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/recyclers/rec-pending-1/verify') &&
              req.method == 'POST') {
            verifiedCalls += 1;
            return http.Response(
              jsonEncode({
                'id': 'rec-pending-1',
                'user_id': 'u-rec-p',
                'facility_name': 'Sahyadri Metal Recyclers',
                'city': 'Pune',
                'accepted_categories': ['metal', 'ewaste'],
                'is_verified': true,
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/admin/audit-logs')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'log-1',
                  'actor_user_id': 'adm-1',
                  'action': 'recycler.verified',
                  'resource_type': 'recycler_profile',
                  'detail': 'Verified EcoMill facility',
                  'created_at': '2026-12-22T10:00:00Z',
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );

      WorkerWelfareService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/worker-welfare/admin/analytics')) {
            return http.Response(
              jsonEncode({
                'enrolled_workers_count': 18,
                'safety_trained_workers': 12,
                'total_enrollments': 25,
                'completed_enrollments': 14,
                'certificates_issued': 11,
                'reported_incidents_count': 2,
                'verified_active_schemes_count': 4,
                'group_initiatives_count': 2,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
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

        expect(find.textContaining('Platform Admin'), findsWidgets);
        expect(find.text('640.5 kg'), findsOneWidget);
        expect(find.text('Sahyadri Metal Recyclers'), findsOneWidget);
        expect(find.text('recycler.verified'), findsOneWidget);
        expect(find.text('Scrap Auctions'), findsWidgets);
        expect(find.text('Open Governance Workspace'), findsOneWidget);
        expect(find.text('Enrolled Workers: 18'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.ensureVisible(find.text('Verify'));
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      expect(verifiedCalls, 1);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );
}
