import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/constants/app_strings.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/user_model.dart';
import 'package:mobile_app/screens/auth/login_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _tokenPayload({
  required String id,
  required String fullName,
  String? email,
  String? phone,
  String role = 'household',
  String accessToken = 'access-jwt-token',
  String refreshToken = 'refresh-jwt-token',
}) {
  return {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'token_type': 'bearer',
    'expires_in': 1800,
    'user': {
      'id': id,
      'full_name': fullName,
      'email': email,
      'phone': phone,
      'role': role,
      'city': 'Pune',
      'area': 'Kothrud',
      'is_active': true,
      'is_verified': false,
      'created_at': '2026-12-06T00:00:00Z',
      'updated_at': '2026-12-06T00:00:00Z',
    },
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
  });

  group('AuthService HTTP Integration Unit Tests', () {
    test('signIn authenticates against /api/v1/auth/login and persists session',
        () async {
      AuthService.instance.setHttpClientForTest(
        MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/auth/login');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['identifier'], 'ananya.joshi@example.com');
          return http.Response(
            jsonEncode(
              _tokenPayload(
                id: 'u-1',
                fullName: 'Ananya Joshi',
                email: 'ananya.joshi@example.com',
                role: 'household',
              ),
            ),
            200,
          );
        }),
      );

      final user = await AuthService.instance.signIn(
        emailOrPhone: 'ananya.joshi@example.com',
        password: 'Password123!',
      );

      expect(user.id, 'u-1');
      expect(user.name, 'Ananya Joshi');
      expect(user.role, UserRole.household);
      expect(user.isGuest, isFalse);
      expect(AuthService.instance.isAuthenticated, isTrue);
      expect(AuthService.instance.accessToken, 'access-jwt-token');
    });

    test('register sends chosen role and restores session on refresh', () async {
      AuthService.instance.setHttpClientForTest(
        MockClient((request) async {
          if (request.url.path == '/api/v1/auth/register') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['role'], 'recycler');
            return http.Response(
              jsonEncode(
                _tokenPayload(
                  id: 'u-2',
                  fullName: 'Green Cycle Facility',
                  email: 'ops@greencycle.in',
                  role: 'recycler',
                  accessToken: 'acc-1',
                  refreshToken: 'ref-1',
                ),
              ),
              201,
            );
          }
          if (request.url.path == '/api/v1/auth/refresh') {
            return http.Response(
              jsonEncode(
                _tokenPayload(
                  id: 'u-2',
                  fullName: 'Green Cycle Facility',
                  email: 'ops@greencycle.in',
                  role: 'recycler',
                  accessToken: 'acc-2',
                  refreshToken: 'ref-2',
                ),
              ),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final user = await AuthService.instance.register(
        fullName: 'Green Cycle Facility',
        email: 'ops@greencycle.in',
        password: 'Password123!',
        role: UserRole.recycler,
      );
      expect(user.role, UserRole.recycler);

      final refreshed = await AuthService.instance.refreshSession();
      expect(refreshed, isTrue);
      expect(AuthService.instance.accessToken, 'acc-2');
      expect(AuthService.instance.refreshToken, 'ref-2');
    });

    test('401 error from server throws AuthException with server detail', () async {
      AuthService.instance.setHttpClientForTest(
        MockClient((_) async {
          return http.Response(
            jsonEncode({'detail': 'Invalid credentials.'}),
            401,
          );
        }),
      );

      expect(
        () => AuthService.instance.signIn(
          emailOrPhone: 'bad@example.com',
          password: 'wrong',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            'Invalid credentials.',
          ),
        ),
      );
    });
  });

  group('LoginScreen & Session Identity Widget Tests', () {
    testWidgets(
        'LoginScreen starts empty, signs in via backend API, and opens HomeScreen & ProfileScreen',
        (WidgetTester tester) async {
      AuthService.instance.setHttpClientForTest(
        MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode(
                _tokenPayload(
                  id: 'u-10',
                  fullName: 'Aarav Mehta',
                  email: 'aarav.mehta@example.com',
                  role: 'household',
                ),
              ),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const LoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final textFields = find.byType(TextFormField);
      expect(textFields, findsNWidgets(2));
      // Sign In must NOT render role selector chips
      expect(find.text('Select Account Role'), findsNothing);
      expect(find.text('Role (for Register or Guest Preview)'), findsNothing);

      await tester.enterText(textFields.at(0), 'aarav.mehta@example.com');
      await tester.enterText(textFields.at(1), 'secret123');

      await tester.ensureVisible(find.text(AppStrings.login).last);
      await tester.tap(find.text(AppStrings.login).last);
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Aarav Mehta'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      expect(find.text('Aarav Mehta'), findsWidgets);
      expect(find.text('aarav.mehta@example.com'), findsOneWidget);
    });

    testWidgets('Register mode submits selected role and creates account',
        (WidgetTester tester) async {
      String? capturedRole;
      AuthService.instance.setHttpClientForTest(
        MockClient((request) async {
          if (request.url.path == '/api/v1/auth/register') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            capturedRole = body['role'] as String?;
            return http.Response(
              jsonEncode(
                _tokenPayload(
                  id: 'u-11',
                  fullName: 'Raju Collector',
                  email: 'raju@example.com',
                  role: capturedRole ?? 'kabadiwala',
                ),
              ),
              201,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const LoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kabadiwala'));
      await tester.pumpAndSettle();

      final textFields = find.byType(TextFormField);
      await tester.enterText(textFields.at(0), 'Raju Collector');
      await tester.enterText(textFields.at(1), 'raju@example.com');
      await tester.enterText(textFields.at(3), 'solar paper brick river');

      await tester.ensureVisible(
        find.widgetWithText(ElevatedButton, 'Create Account'),
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create Account'));
      await tester.pumpAndSettle();

      expect(capturedRole, 'kabadiwala');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(AuthService.instance.currentUser?.role, UserRole.kabadiwala);
    });

    testWidgets('Explore as Guest starts guest preview session cleanly',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const LoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text(AppStrings.exploreAsGuest));
      await tester.tap(find.text(AppStrings.exploreAsGuest));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Guest Explorer'), findsOneWidget);
      expect(AuthService.instance.currentUser?.isGuest, isTrue);
    });
  });
}
