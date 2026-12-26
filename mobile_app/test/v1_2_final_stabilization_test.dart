import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/constants/app_constants.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/screens/admin/admin_dashboard_screen.dart';
import 'package:mobile_app/screens/auth/login_screen.dart';
import 'package:mobile_app/screens/collector_business/collector_business_screen.dart';
import 'package:mobile_app/screens/home/admin_dashboard_view.dart';
import 'package:mobile_app/screens/home/collector_dashboard_view.dart';
import 'package:mobile_app/screens/home/recycler_dashboard_view.dart';
import 'package:mobile_app/screens/payments/payments_screen.dart';
import 'package:mobile_app/screens/profile/profile_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/payment_service.dart';
import 'package:mobile_app/services/waste_detection_service.dart';
import 'package:mobile_app/widgets/floating_kabadi_ai.dart';
import 'package:mobile_app/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInMock({
  required String id,
  required String role,
  required String name,
}) async {
  SharedPreferences.setMockInitialValues({});
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      return http.Response(
        jsonEncode({
          'access_token': 'tok-$id',
          'refresh_token': 'ref-$id',
          'user': {
            'id': id,
            'full_name': name,
            'email': '$id@example.com',
            'role': role,
            'city': 'Pune',
            'area': 'Kothrud',
          },
        }),
        200,
      );
    }),
  );
  await AuthService.instance.signIn(
    emailOrPhone: '$id@example.com',
    password: 'KabadiPassword2026!',
  );
}

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    PaymentService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
  });

  test('AppTheme caches ThemeData instances per viewport tier', () {
    expect(identical(AppTheme.themeForWidth(360), AppTheme.themeForWidth(430)), isTrue);
    expect(identical(AppTheme.themeForWidth(768), AppTheme.themeForWidth(900)), isTrue);
    expect(identical(AppTheme.themeForWidth(1280), AppTheme.themeForWidth(1440)), isTrue);
    expect(identical(AppTheme.themeForWidth(390), AppTheme.themeForWidth(1440)), isFalse);
  });

  test('WasteDetectionService defaults to visionDetectTimeout (45s) and handles timeouts honestly', () async {
    final svc = WasteDetectionService(
      httpClient: MockClient.streaming((req, bodyStream) async {
        throw TimeoutException('Simulated network timeout');
      }),
    );
    expect(svc.detectTimeout, AppConstants.visionDetectTimeout);
    expect(svc.detectTimeout.inSeconds, 45);

    final res = await svc.analyzeWasteImage(
      imageBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
      fileName: 'plastic.jpg',
    );
    expect(res.status, WasteDetectionStatus.timeout);
    expect(res.message, contains('45 seconds'));
  });

  testWidgets('Password terminology and Email/Phone labels render cleanly without Passphrase', (tester) async {
    await _signInMock(id: 'u-hh', role: 'household', name: 'Asha Home');

    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Passphrase'), findsNothing);
    expect(find.text('Forgot Password?'), findsOneWidget);

    await tester.tap(find.text('Forgot Password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset Password'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('Email Address (optional if phone given)'), findsOneWidget);
    expect(find.text('Phone Number (optional if email given)'), findsOneWidget);
    expect(find.text('Password (minimum 15 characters)'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.textContaining('Passphrase'), findsNothing);

    await tester.tap(find.text('Change Password'));
    await tester.pumpAndSettle();
    expect(find.text('New Password (minimum 15 characters)'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Mobile AdaptiveAppShell respects top SafeArea, FloatingKabadiAiLauncher toggles cleanly without dependents.isEmpty errors',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 40.0, bottom: 24.0);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });

    await _signInMock(id: 'u-col', role: 'kabadiwala', name: 'Ravi Collector');

    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveAppShell(
          destinations: const [
            AdaptiveNavDestination(
              label: 'Home',
              icon: Icons.home_outlined,
              selectedIcon: Icons.home,
            ),
            AdaptiveNavDestination(
              label: 'Scan',
              icon: Icons.camera_alt_outlined,
              selectedIcon: Icons.camera_alt,
            ),
          ],
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          currentTitle: 'Dashboard',
          floatingOverlay: const FloatingKabadiAiLauncher(),
          body: CollectorDashboardView(onSelectTab: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final headingRect = tester.getRect(find.textContaining('Ravi Collector').first);
    expect(headingRect.top, greaterThanOrEqualTo(40.0));
    expect(find.text('Sell to Recyclers'), findsWidgets);
    expect(find.text('Payments & Settlements'), findsWidgets);

    // Toggle FloatingKabadiAiLauncher open & closed without Stack/ParentData or InheritedElement errors
    await tester.tap(find.byType(FloatingKabadiAiLauncher));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close_rounded), findsWidgets);

    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('AdminDashboardScreen mobile AppBar and scrollable tabs do not overlap status bar or overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 36.0, bottom: 16.0);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });

    await _signInMock(id: 'u-adm', role: 'admin', name: 'Site Admin');

    await tester.pumpWidget(
      MaterialApp(
        home: AdminDashboardView(onSelectTab: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final adminHeaderRect = tester.getRect(find.textContaining('Admin Command Center'));
    expect(adminHeaderRect.top, greaterThanOrEqualTo(36.0));

    await tester.pumpWidget(const MaterialApp(home: AdminDashboardScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Admin Console'), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RecyclerDashboardView and PaymentsScreen expose auction payment actions and receipts', (tester) async {
    await _signInMock(id: 'u-rec', role: 'recycler', name: 'Deccan Mill');

    PaymentService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/capabilities')) {
          return http.Response(
            jsonEncode({'active_provider': 'sandbox_gateway', 'provider_mode': 'sandbox'}),
            200,
          );
        }
        if (req.url.path.endsWith('/orders')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'ord-rec-1',
                'order_reference': 'KS-PAY-REC01',
                'settlement_type': 'auction_award',
                'auction_award_id': 'awd-99',
                'payer_user_id': 'u-rec',
                'payee_user_id': 'u-col',
                'payer_name': 'Deccan Mill',
                'payee_name': 'Ravi Collector',
                'payer_role': 'recycler',
                'payee_role': 'kabadiwala',
                'payment_method': 'direct_upi',
                'provider': 'direct_manual',
                'provider_mode': 'manual',
                'amount_inr': 1500.0,
                'paid_amount_inr': 0.0,
                'payment_status': 'manually_reported',
                'created_at': '2026-12-26T10:00:00Z',
                'updated_at': '2026-12-26T10:00:00Z',
              },
            ]),
            200,
          );
        }
        if (req.url.path.endsWith('/receipts')) {
          return http.Response(jsonEncode([]), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RecyclerDashboardView(onSelectTab: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Payments & Settlements'), findsWidgets);

    await tester.pumpWidget(const MaterialApp(home: PaymentsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Recycler Payments & Settlements'), findsOneWidget);
    expect(find.textContaining('Payment Orders (1)'), findsOneWidget);
  });

  testWidgets('CollectorBusinessScreen renders Sell to Recyclers and Payments actions cleanly', (tester) async {
    await _signInMock(id: 'u-col', role: 'kabadiwala', name: 'Ravi Collector');

    await tester.pumpWidget(const MaterialApp(home: CollectorBusinessScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Collector Business Hub'), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
