import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/notification_model.dart';
import 'package:mobile_app/providers/notification_provider.dart';
import 'package:mobile_app/screens/home/admin_dashboard_view.dart';
import 'package:mobile_app/screens/home/collector_dashboard_view.dart';
import 'package:mobile_app/screens/home/household_dashboard_view.dart';
import 'package:mobile_app/screens/home/recycler_dashboard_view.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/services/auction_service.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/collector_business_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/notification_service.dart';
import 'package:mobile_app/services/worker_welfare_service.dart';
import 'package:mobile_app/widgets/notifications/notification_badge_button.dart';
import 'package:mobile_app/widgets/notifications/notification_centre_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInUser({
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
    password: 'KabadiPassphrase2026!',
  );
}

void main() {
  tearDown(() async {
    NotificationProvider.instance.clearSession();
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    NotificationService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    AuctionService.instance.resetHttpClientForTest();
    CollectorBusinessService.instance.resetHttpClientForTest();
    WorkerWelfareService.instance.resetHttpClientForTest();
  });

  group('V1.2 Notification Model, Service & Provider Tests', () {
    test('Notification models parse paginated backend responses', () {
      final listResp = NotificationListResponseModel.fromJson({
        'items': [
          {
            'id': 'n-1',
            'user_id': 'u-1',
            'event_type': 'pickup.assigned',
            'title': 'Pickup Assigned',
            'body': 'Collector assigned.',
            'category': 'pickup',
            'resource_type': 'pickup_request',
            'resource_id': 'pk-1',
            'priority': 'high',
            'is_read': false,
            'created_at': '2026-12-25T10:00:00Z',
          },
        ],
        'unread_count': 1,
        'total': 3,
      });
      expect(listResp.unreadCount, 1);
      expect(listResp.total, 3);
      expect(listResp.items.first.resourceType, 'pickup_request');
      expect(listResp.items.first.isRead, isFalse);

      final markAll = MarkAllReadResponseModel.fromJson({
        'marked_count': 2,
        'unread_count': 0,
      });
      expect(markAll.markedCount, 2);
      expect(markAll.unreadCount, 0);
    });

    test(
      'NotificationProvider supports pagination, mark-read, mark-all-read, errors & logout isolation',
      () async {
        await _signInUser(id: 'u-1', role: 'household', name: 'Asha');
        var unreadCount = 2;
        final page1 = [
          {
            'id': 'n-1',
            'user_id': 'u-1',
            'event_type': 'offer.submitted',
            'title': 'New Offer',
            'body': 'Collector offered INR 20/kg',
            'category': 'offer',
            'resource_type': 'pickup_offer',
            'resource_id': 'of-1',
            'priority': 'normal',
            'is_read': false,
            'created_at': '2026-12-25T12:00:00Z',
          },
        ];
        final page2 = [
          {
            'id': 'n-2',
            'user_id': 'u-1',
            'event_type': 'pickup.started',
            'title': 'Pickup Started',
            'body': 'Collector on the way',
            'category': 'pickup',
            'resource_type': 'pickup_request',
            'resource_id': 'pk-1',
            'priority': 'high',
            'is_read': false,
            'created_at': '2026-12-25T11:00:00Z',
          },
        ];

        var failNextFetch = false;
        NotificationService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.method == 'GET' && req.url.path.endsWith('/unread-count')) {
              return http.Response(
                jsonEncode({'unread_count': unreadCount}),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path.endsWith('/notifications')) {
              if (failNextFetch) {
                failNextFetch = false;
                return http.Response('{"detail":"Service unavailable"}', 503);
              }
              final offset = int.tryParse(req.url.queryParameters['offset'] ?? '0') ?? 0;
              return http.Response(
                jsonEncode({
                  'items': offset == 0 ? page1 : page2,
                  'unread_count': unreadCount,
                  'total': 2,
                }),
                200,
              );
            }
            if (req.method == 'PATCH' && req.url.path.endsWith('/n-1/read')) {
              page1[0]['is_read'] = true;
              unreadCount = 1;
              return http.Response(jsonEncode(page1[0]), 200);
            }
            if (req.method == 'POST' && req.url.path.endsWith('/read-all')) {
              unreadCount = 0;
              return http.Response(
                jsonEncode({'marked_count': 1, 'unread_count': 0}),
                200,
              );
            }
            return http.Response('{}', 404);
          }),
        );

        final provider = NotificationProvider();
        await provider.syncForUser('u-1');
        expect(provider.items.length, 1);
        expect(provider.unreadCount, 2);
        expect(provider.hasMore, isTrue);

        await provider.loadMore();
        expect(provider.items.length, 2);
        expect(provider.hasMore, isFalse);

        final readOk = await provider.markRead('n-1');
        expect(readOk, isTrue);
        expect(provider.items.first.isRead, isTrue);
        expect(provider.unreadCount, 1);

        final allOk = await provider.markAllRead();
        expect(allOk, isTrue);
        expect(provider.unreadCount, 0);

        failNextFetch = true;
        await provider.refresh();
        expect(provider.error, contains('Service unavailable'));

        // Logout / user change clears previous user notifications immediately
        await provider.syncForUser(null);
        expect(provider.items, isEmpty);
        expect(provider.unreadCount, 0);
        expect(provider.error, isNull);
      },
    );

    test('NotificationNavigator routes safely by resource type and role', () {
      const pickupNote = UserNotificationModel(
        id: 'n1',
        userId: 'u1',
        eventType: 'pickup.assigned',
        title: 'Pickup Assigned',
        body: 'Assigned',
        category: 'pickup',
        resourceType: 'pickup_request',
        resourceId: 'pk-1',
      );
      expect(
        NotificationNavigator.resolveDestination(pickupNote),
        isA<PickupsScreen>(),
      );

      const recyclerNote = UserNotificationModel(
        id: 'n2',
        userId: 'u2',
        eventType: 'recycler.verification_verified',
        title: 'Verified',
        body: 'Approved',
        category: 'verification',
        resourceType: 'recycler_profile',
        resourceId: 'rp-1',
      );
      expect(
        NotificationNavigator.resolveDestination(recyclerNote),
        isA<RecyclersScreen>(),
      );

      const unknownNote = UserNotificationModel(
        id: 'n3',
        userId: 'u1',
        eventType: 'system.notice',
        title: 'System Notice',
        body: 'General update',
        category: 'system',
        resourceType: 'unknown_kind',
      );
      expect(NotificationNavigator.resolveDestination(unknownNote), isNull);
    });
  });

  group('V1.2 Notification Centre UI & Four-Dashboard Access Tests', () {
    testWidgets('NotificationCentreSheet displays empty state cleanly', (
      WidgetTester tester,
    ) async {
      await _signInUser(id: 'u-empty', role: 'household', name: 'Empty User');
      NotificationService.instance.setHttpClientForTest(
        MockClient((req) async {
          return http.Response(
            jsonEncode({'items': [], 'unread_count': 0, 'total': 0}),
            200,
          );
        }),
      );
      final provider = NotificationProvider();
      await provider.syncForUser('u-empty');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: NotificationCentreSheet(provider: provider)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No notifications found for the current filter.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'All four dashboards expose persistent NotificationBadgeButton on mobile & desktop',
      (WidgetTester tester) async {
        EcosystemService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/analytics/summary')) {
              return http.Response(
                jsonEncode({
                  'scope': 'household',
                  'total_listings': 0,
                  'open_listings': 0,
                  'completed_pickups': 0,
                  'total_verified_weight_kg': 0,
                  'estimated_co2_saved_kg': 0,
                  'total_transaction_amount_inr': 0,
                  'verified_recyclers_count': 0,
                  'total_scrap_dna_passports': 0,
                  'recent_activities': [],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/recyclers/me')) {
              return http.Response(
                jsonEncode({
                  'id': 'rp-1',
                  'user_id': 'rec-1',
                  'facility_name': 'Eco Plant',
                  'accepted_categories': ['Plastic'],
                  'is_verified': true,
                  'verification_status': 'verified',
                  'doorstep_pickup': true,
                }),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        );
        ListingService.instance.setHttpClientForTest(
          MockClient((_) async => http.Response('[]', 200)),
        );
        AuctionService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/my-awards')) {
              return http.Response(
                jsonEncode({'seller_awards': [], 'recycler_awards': []}),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        );
        CollectorBusinessService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/dashboard')) {
              return http.Response(
                jsonEncode({
                  'collected_quantity_kg': '0',
                  'sold_quantity_kg': '0',
                  'revenue_inr': '0',
                  'expenses_inr': '0',
                  'net_profit_inr': '0',
                  'outstanding_receivables_inr': '0',
                  'outstanding_payables_inr': '0',
                  'available_inventory_kg': '0',
                }),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        );
        WorkerWelfareService.instance.setHttpClientForTest(
          MockClient((_) async => http.Response('{}', 200)),
        );
        NotificationService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/unread-count')) {
              return http.Response(jsonEncode({'unread_count': 1}), 200);
            }
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'n-dash',
                    'user_id': 'u',
                    'event_type': 'pickup.assigned',
                    'title': 'Persistent Notice',
                    'body': 'Real backend update.',
                    'category': 'pickup',
                    'priority': 'normal',
                    'is_read': false,
                  },
                ],
                'unread_count': 1,
                'total': 1,
              }),
              200,
            );
          }),
        );

        final views = <({String id, String role, String name, Widget child})>[
          (
            id: 'hh-1',
            role: 'household',
            name: 'Household User',
            child: HouseholdDashboardView(onSelectTab: (_) {}),
          ),
          (
            id: 'col-1',
            role: 'kabadiwala',
            name: 'Collector User',
            child: CollectorDashboardView(onSelectTab: (_) {}),
          ),
          (
            id: 'rec-1',
            role: 'recycler',
            name: 'Recycler User',
            child: RecyclerDashboardView(onSelectTab: (_) {}),
          ),
          (
            id: 'adm-1',
            role: 'admin',
            name: 'Admin User',
            child: AdminDashboardView(onSelectTab: (_) {}),
          ),
        ];

        for (final size in const [Size(390, 844), Size(1440, 900)]) {
          await tester.binding.setSurfaceSize(size);
          for (final entry in views) {
            await _signInUser(id: entry.id, role: entry.role, name: entry.name);
            NotificationProvider.instance.bindToAuthSession();
            await NotificationProvider.instance.syncForUser(entry.id);

            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(body: entry.child),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.byType(NotificationBadgeButton), findsOneWidget);
            expect(tester.takeException(), isNull, reason: '${entry.role} at $size');
          }
        }
        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );
  });
}
