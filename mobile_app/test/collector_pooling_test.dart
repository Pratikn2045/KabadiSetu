import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/screens/collector_pooling/collector_pooling_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/collector_business_service.dart';
import 'package:mobile_app/services/collector_pooling_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';

Future<void> _signInWithRole(String role, String name) async {
  SharedPreferences.setMockInitialValues({});
  await AuthService.instance.signOut(notifyServer: false);
  AuthService.instance.setHttpClientForTest(
    MockClient((request) async {
      if (request.url.path.endsWith('/auth/login')) {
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
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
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

void main() {
  tearDown(() async {
    AuthService.instance.resetHttpClientForTest();
    CollectorBusinessService.instance.resetHttpClientForTest();
    CollectorPoolingService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets('HomeScreen shows Collective Scrap Pooling only to collectors and admins',
      (tester) async {
    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/listings')) return http.Response('[]', 200);
        if (req.url.path.endsWith('/pickups')) return http.Response('[]', 200);
        return http.Response('{}', 200);
      }),
    );

    await _signInWithRole('household', 'House User');
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Collective Scrap Pooling'), findsNothing);

    await _signInWithRole('kabadiwala', 'Kabadi User');
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Collective Scrap Pooling'), findsOneWidget);
  });

  testWidgets(
      'CollectorPoolingScreen renders Groups, Pools, Matches, Pool Detail and error retry',
      (tester) async {
    await _signInWithRole('kabadiwala', 'Ramesh Kabadi');

    bool failInitial = true;
    final groupsJson = [
      {
        'id': 'grp-1',
        'name': 'Swargate Plastic Collective',
        'description': 'Clean PET pooling group',
        'leader_user_id': 'user-kabadiwala',
        'leader_name': 'Ramesh Kabadi',
        'city': 'Pune',
        'area': 'Swargate',
        'primary_material': 'plastic',
        'is_active': true,
        'active_member_count': 2,
        'active_pool_count': 1,
        'my_membership_status': 'active',
        'my_member_role': 'leader',
        'created_at': '2026-12-20T10:00:00Z',
        'updated_at': '2026-12-20T10:00:00Z',
      },
    ];
    final poolDetailJson = {
      'id': 'pool-1',
      'group_id': 'grp-1',
      'group_name': 'Swargate Plastic Collective',
      'created_by_user_id': 'user-kabadiwala',
      'created_by_name': 'Ramesh Kabadi',
      'title': 'Swargate PET Batch',
      'material_category': 'plastic',
      'material_grade': 'pet_clear',
      'accepted_quality': 'clean',
      'unit': 'kg',
      'target_quantity': '200.000',
      'min_threshold_quantity': '100.000',
      'city': 'Pune',
      'area': 'Swargate',
      'status': 'collecting',
      'proposed_quantity': '15.000',
      'available_quantity': '110.000',
      'reserved_quantity': '0.000',
      'withdrawn_quantity': '5.000',
      'completed_quantity': '0.000',
      'total_committed_quantity': '110.000',
      'contributor_count': 2,
      'threshold_met': true,
      'all_contributors_approved_for_commit': false,
      'created_at': '2026-12-20T10:05:00Z',
      'updated_at': '2026-12-20T10:15:00Z',
      'inventory_breakdown': {
        'pool_id': 'pool-1',
        'target_quantity': '200.000',
        'min_threshold_quantity': '100.000',
        'proposed_quantity': '15.000',
        'available_quantity': '110.000',
        'reserved_quantity': '0.000',
        'withdrawn_quantity': '5.000',
        'completed_quantity': '0.000',
        'total_committed_quantity': '110.000',
        'remaining_to_target': '90.000',
        'threshold_met': true,
        'all_contributors_approved_for_commit': false,
        'material_breakdown': [
          {
            'material_category': 'plastic',
            'material_grade': 'pet_clear',
            'unit': 'kg',
            'proposed_quantity': '15.000',
            'available_quantity': '110.000',
            'reserved_quantity': '0.000',
            'withdrawn_quantity': '5.000',
            'completed_quantity': '0.000',
            'total_active_quantity': '110.000',
          }
        ],
        'contributor_attribution': [
          {
            'collector_user_id': 'user-kabadiwala',
            'collector_name': 'Ramesh Kabadi',
            'proposed_quantity': '15.000',
            'available_quantity': '70.000',
            'reserved_quantity': '0.000',
            'withdrawn_quantity': '5.000',
            'completed_quantity': '0.000',
            'active_quantity': '70.000',
            'share_percentage': '63.64',
            'all_active_approved_for_commit': false,
          }
        ],
      },
      'contributions': [
        {
          'id': 'c-1',
          'pool_id': 'pool-1',
          'collector_user_id': 'user-kabadiwala',
          'collector_name': 'Ramesh Kabadi',
          'material_category': 'plastic',
          'material_grade': 'pet_clear',
          'quality': 'clean',
          'quantity': '70.000',
          'unit': 'kg',
          'source_type': 'inventory_lot',
          'contribution_date': '2026-12-20',
          'consent_confirmed': true,
          'status': 'accepted',
          'member_approved_for_commit': false,
          'created_at': '2026-12-20T10:10:00Z',
          'updated_at': '2026-12-20T10:10:00Z',
        }
      ],
      'lifecycle_events': [
        {
          'id': 'ev-1',
          'pool_id': 'pool-1',
          'actor_name': 'Ramesh Kabadi',
          'event_type': 'pool_created',
          'to_status': 'open',
          'notes': 'Pool opened',
          'created_at': '2026-12-20T10:05:00Z',
        }
      ],
    };

    CollectorBusinessService.instance.setHttpClientForTest(
      MockClient((req) async => http.Response('[]', 200)),
    );

    CollectorPoolingService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (failInitial) {
          return http.Response(
            jsonEncode({'detail': 'Temporary pooling outage'}),
            500,
          );
        }
        final path = req.url.path;
        if (path.endsWith('/collector/pooling/groups')) {
          return http.Response(jsonEncode(groupsJson), 200);
        }
        if (path.endsWith('/collector/pooling/pools')) {
          return http.Response(jsonEncode([poolDetailJson]), 200);
        }
        if (path.endsWith('/collector/pooling/matches/pools')) {
          return http.Response(
            jsonEncode({
              'collector_user_id': 'user-kabadiwala',
              'geolocation_available': false,
              'distance_note':
                  'Geolocation coordinates are unavailable; recommendations match city, area, compatible material stock, and threshold fit without fabricating distance.',
              'recommendations': [
                {
                  'pool_id': 'pool-1',
                  'group_id': 'grp-1',
                  'group_name': 'Swargate Plastic Collective',
                  'title': 'Swargate PET Batch',
                  'material_category': 'plastic',
                  'accepted_quality': 'clean',
                  'unit': 'kg',
                  'status': 'collecting',
                  'target_quantity': '200.000',
                  'remaining_to_target': '90.000',
                  'my_compatible_available_quantity': '40.000',
                  'participation_status': 'confirmed_member',
                  'suitability_score': 82.0,
                  'match_reasons': ['Matches your 40.000 kg plastic inventory'],
                }
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/collector/pooling/pools/pool-1/recommendations')) {
          return http.Response(
            jsonEncode({
              'pool_id': 'pool-1',
              'material_category': 'plastic',
              'unit': 'kg',
              'remaining_to_target': '90.000',
              'geolocation_available': false,
              'distance_note': 'Geolocation coordinates are unavailable.',
              'recommendations': [],
            }),
            200,
          );
        }
        if (path.endsWith('/collector/pooling/pools/pool-1')) {
          return http.Response(jsonEncode(poolDetailJson), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(const MaterialApp(home: CollectorPoolingScreen()));
    await tester.pumpAndSettle();

    // Error state and retry
    expect(find.text('Temporary pooling outage'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    failInitial = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    // Groups tab
    expect(find.text('Swargate Plastic Collective'), findsOneWidget);

    // Switch to Pools tab & inspect Pool detail sheet
    await tester.tap(find.text('Pools'));
    await tester.pumpAndSettle();
    expect(find.text('Swargate PET Batch'), findsOneWidget);

    await tester.tap(find.text('Swargate PET Batch'));
    await tester.pumpAndSettle();
    expect(
      find.text('Contributor Attribution & Ownership Share'),
      findsOneWidget,
    );
    expect(find.text('Approve Commit'), findsOneWidget);

    // Close bottom sheet
    Navigator.of(tester.element(find.text('Approve Commit'))).pop();
    await tester.pumpAndSettle();

    // Switch to Matches tab
    await tester.tap(find.text('Matches'));
    await tester.pumpAndSettle();
    expect(find.text('CONFIRMED MEMBER'), findsOneWidget);
    expect(find.textContaining('without fabricating distance'), findsOneWidget);
  });

  testWidgets(
      'Ready partial approvals show pending correctly and completed pool preserves approved state without active stock confusion',
      (tester) async {
    await _signInWithRole('kabadiwala', 'Collector One');

    final readyPoolJson = {
      'id': 'pool-ready',
      'group_id': 'grp-1',
      'group_name': 'Tri Collective',
      'created_by_user_id': 'user-kabadiwala',
      'created_by_name': 'Collector One',
      'title': 'Ready PET Pool',
      'material_category': 'plastic',
      'accepted_quality': 'clean',
      'unit': 'kg',
      'target_quantity': '20.000',
      'min_threshold_quantity': '10.000',
      'status': 'ready',
      'proposed_quantity': '0.000',
      'available_quantity': '0.000',
      'reserved_quantity': '10.000',
      'withdrawn_quantity': '0.000',
      'completed_quantity': '0.000',
      'total_committed_quantity': '10.000',
      'contributor_count': 2,
      'threshold_met': true,
      'all_contributors_approved_for_commit': false,
      'inventory_breakdown': {
        'pool_id': 'pool-ready',
        'target_quantity': '20.000',
        'min_threshold_quantity': '10.000',
        'reserved_quantity': '10.000',
        'total_committed_quantity': '10.000',
        'remaining_to_target': '10.000',
        'threshold_met': true,
        'all_contributors_approved_for_commit': false,
        'material_breakdown': [],
        'contributor_attribution': [
          {
            'collector_user_id': 'user-kabadiwala',
            'collector_name': 'Collector One',
            'active_quantity': '5.000',
            'completed_quantity': '0.000',
            'committed_quantity': '5.000',
            'share_percentage': '50.00',
            'all_active_approved_for_commit': true,
            'latest_approved_at': '2026-12-20T12:00:00Z',
          },
          {
            'collector_user_id': 'user-peer',
            'collector_name': 'Collector Two',
            'active_quantity': '5.000',
            'completed_quantity': '0.000',
            'committed_quantity': '5.000',
            'share_percentage': '50.00',
            'all_active_approved_for_commit': false,
          },
        ],
      },
      'contributions': [
        {
          'id': 'rc-1',
          'pool_id': 'pool-ready',
          'collector_user_id': 'user-kabadiwala',
          'collector_name': 'Collector One',
          'material_category': 'plastic',
          'quality': 'clean',
          'quantity': '5.000',
          'unit': 'kg',
          'source_type': 'inventory_lot',
          'contribution_date': '2026-12-20',
          'consent_confirmed': true,
          'status': 'reserved',
          'member_approved_for_commit': true,
          'approved_at': '2026-12-20T12:00:00Z',
        },
        {
          'id': 'rc-2',
          'pool_id': 'pool-ready',
          'collector_user_id': 'user-peer',
          'collector_name': 'Collector Two',
          'material_category': 'plastic',
          'quality': 'clean',
          'quantity': '5.000',
          'unit': 'kg',
          'source_type': 'inventory_lot',
          'contribution_date': '2026-12-20',
          'consent_confirmed': true,
          'status': 'reserved',
          'member_approved_for_commit': false,
        },
      ],
      'lifecycle_events': [],
    };

    final completedPoolJson = {
      'id': 'pool-done',
      'group_id': 'grp-1',
      'group_name': 'Tri Collective',
      'created_by_user_id': 'user-kabadiwala',
      'created_by_name': 'Collector One',
      'title': 'Completed 15kg PET Pool',
      'material_category': 'plastic',
      'accepted_quality': 'clean',
      'unit': 'kg',
      'target_quantity': '20.000',
      'min_threshold_quantity': '15.000',
      'status': 'completed',
      'completed_reference': null,
      'proposed_quantity': '0.000',
      'available_quantity': '0.000',
      'reserved_quantity': '0.000',
      'withdrawn_quantity': '0.000',
      'completed_quantity': '15.000',
      'total_committed_quantity': '15.000',
      'contributor_count': 3,
      'threshold_met': true,
      'all_contributors_approved_for_commit': true,
      'inventory_breakdown': {
        'pool_id': 'pool-done',
        'target_quantity': '20.000',
        'min_threshold_quantity': '15.000',
        'reserved_quantity': '0.000',
        'completed_quantity': '15.000',
        'total_committed_quantity': '15.000',
        'remaining_to_target': '5.000',
        'threshold_met': true,
        'all_contributors_approved_for_commit': true,
        'material_breakdown': [],
        'contributor_attribution': [
          for (final entry in [
            ('user-kabadiwala', 'Collector One'),
            ('user-2', 'Collector Two'),
            ('user-3', 'Collector Three'),
          ])
            {
              'collector_user_id': entry.$1,
              'collector_name': entry.$2,
              'active_quantity': '0.000',
              'completed_quantity': '5.000',
              'committed_quantity': '5.000',
              'share_percentage': '33.33',
              'all_active_approved_for_commit': true,
              'latest_approved_at': '2026-12-20T12:15:00Z',
            },
        ],
      },
      'contributions': [
        for (final idx in [1, 2, 3])
          {
            'id': 'dc-$idx',
            'pool_id': 'pool-done',
            'collector_user_id': idx == 1 ? 'user-kabadiwala' : 'user-$idx',
            'collector_name': 'Collector $idx',
            'material_category': 'plastic',
            'quality': 'clean',
            'quantity': '5.000',
            'unit': 'kg',
            'source_type': 'inventory_lot',
            'contribution_date': '2026-12-20',
            'consent_confirmed': true,
            'status': 'completed',
            'member_approved_for_commit': true,
            'approved_at': '2026-12-20T12:15:00Z',
          },
      ],
      'lifecycle_events': [
        {
          'id': 'ev-done',
          'pool_id': 'pool-done',
          'event_type': 'pool_completed',
          'to_status': 'completed',
          'notes': 'Pool completed with full contributor approval.',
          'created_at': '2026-12-20T12:20:00Z',
        },
      ],
    };

    CollectorBusinessService.instance.setHttpClientForTest(
      MockClient((_) async => http.Response('[]', 200)),
    );
    CollectorPoolingService.instance.setHttpClientForTest(
      MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/collector/pooling/groups')) {
          return http.Response('[]', 200);
        }
        if (path.endsWith('/collector/pooling/pools')) {
          return http.Response(
            jsonEncode([readyPoolJson, completedPoolJson]),
            200,
          );
        }
        if (path.endsWith('/collector/pooling/matches/pools')) {
          return http.Response(
            jsonEncode({
              'collector_user_id': 'user-kabadiwala',
              'geolocation_available': false,
              'distance_note': 'Unavailable',
              'recommendations': [],
            }),
            200,
          );
        }
        if (path.endsWith('/collector/pooling/pools/pool-ready')) {
          return http.Response(jsonEncode(readyPoolJson), 200);
        }
        if (path.endsWith('/collector/pooling/pools/pool-done')) {
          return http.Response(jsonEncode(completedPoolJson), 200);
        }
        if (path.endsWith('/recommendations')) {
          return http.Response(
            jsonEncode({
              'pool_id': 'pool-ready',
              'material_category': 'plastic',
              'unit': 'kg',
              'remaining_to_target': '5.000',
              'geolocation_available': false,
              'distance_note': 'Unavailable',
              'recommendations': [],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(const MaterialApp(home: CollectorPoolingScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pools'));
    await tester.pumpAndSettle();

    // 1. Ready pool with 1/2 approvals shows APPROVED and APPROVAL PENDING accurately
    await tester.tap(find.text('Ready PET Pool'));
    await tester.pumpAndSettle();
    expect(find.text('APPROVALS PENDING'), findsOneWidget);
    expect(find.text('APPROVED'), findsOneWidget);
    expect(find.text('APPROVAL PENDING'), findsOneWidget);
    expect(find.textContaining('Active: 5.0 kg'), findsNWidgets(2));

    Navigator.of(tester.element(find.text('APPROVALS PENDING'))).pop();
    await tester.pumpAndSettle();

    // 2. Completed pool shows ALL CONTRIBUTORS APPROVED, COMPLETED • APPROVED, and Completed: 5.0 kg (never Approval Pending or Active: 5.0 kg)
    await tester.tap(find.text('Completed 15kg PET Pool'));
    await tester.pumpAndSettle();
    expect(find.text('ALL CONTRIBUTORS APPROVED'), findsOneWidget);
    expect(find.text('COMPLETED • APPROVED'), findsNWidgets(3));
    expect(find.textContaining('Completed: 5.0 kg'), findsNWidgets(3));
    expect(find.textContaining('Active: 5.0 kg'), findsNothing);
    expect(find.textContaining('Approval Pending'), findsNothing);
    expect(find.text('APPROVAL PENDING'), findsNothing);
  });
}
