import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/screens/auctions/auctions_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/services/auction_service.dart';
import 'package:mobile_app/services/auth_service.dart';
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
              'area': 'Kothrud',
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

Map<String, dynamic> _auctionJson({
  required String id,
  required String code,
  required String kind,
  required String sellerId,
  required String title,
  required String status,
  required bool sealedHidden,
  int bidCount = 0,
  bool hasTopTie = false,
  Map<String, dynamic>? myBid,
  List<Map<String, dynamic>> bids = const [],
  Map<String, dynamic>? award,
}) {
  return {
    'id': id,
    'auction_code': code,
    'auction_kind': kind,
    'seller_user_id': sellerId,
    'seller_name': 'Seller User',
    'seller_role': kind == 'collective' ? 'kabadiwala' : 'household',
    'collector_group_id': kind == 'collective' ? 'grp-1' : null,
    'group_name': kind == 'collective' ? 'Kothrud Collective' : null,
    'scrap_pool_id': kind == 'collective' ? 'pool-1' : null,
    'waste_listing_id': kind == 'individual' ? 'list-1' : null,
    'collector_inventory_item_id': null,
    'title': title,
    'description': 'Sorted recyclable material',
    'material_category': 'plastic',
    'material_grade': 'HDPE',
    'quality': 'clean',
    'quantity': '30.000',
    'unit': 'kg',
    'reserve_price_total': '900.00',
    'reserve_price_per_unit': '30.00',
    'city': 'Pune',
    'area': 'Kothrud',
    'allowed_cities': ['Pune'],
    'image_url': null,
    'status': status,
    'allow_bid_revision': true,
    'authorization_confirmed': true,
    'lot_locked': true,
    'sealed_bids_hidden': sealedHidden,
    'bid_count': bidCount,
    'has_bids': bidCount > 0,
    'starts_at': '2026-12-20T08:00:00Z',
    'closes_at': '2026-12-21T08:00:00Z',
    'closed_at': status == 'closed' ? '2026-12-20T12:00:00Z' : null,
    'awarded_at': null,
    'settled_at': null,
    'cancelled_at': null,
    'cancellation_reason': null,
    'created_at': '2026-12-20T08:00:00Z',
    'updated_at': '2026-12-20T12:00:00Z',
    'my_bid': myBid,
    'bids': bids,
    'my_bid_history': const [],
    'award': award,
    'audit_events': const [],
    'has_top_tie': hasTopTie,
  };
}

void main() {
  tearDown(() async {
    AuthService.instance.resetHttpClientForTest();
    AuctionService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets('HomeScreen surfaces Scrap Auctions cleanly for every role without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/listings')) return http.Response('[]', 200);
        if (req.url.path.endsWith('/pickups')) return http.Response('[]', 200);
        return http.Response('{}', 200);
      }),
    );

    for (final role in ['household', 'kabadiwala', 'recycler', 'admin']) {
      await _signInWithRole(role, 'User $role');
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Scrap Auctions'), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Seller sees sealed-bid notice pre-close, top-tie comparison post-close, and responsive layout on 1440px and 390px',
      (tester) async {
    await _signInWithRole('kabadiwala', 'Raju Collector');

    final openAuc = _auctionJson(
      id: 'auc-open',
      code: 'AUC-1001',
      kind: 'individual',
      sellerId: 'user-kabadiwala',
      title: 'Clean PET Bottles Bundle',
      status: 'open',
      sealedHidden: true,
      bidCount: 2,
    );
    final closedAuc = _auctionJson(
      id: 'auc-closed',
      code: 'AUC-1002',
      kind: 'individual',
      sellerId: 'user-kabadiwala',
      title: 'Sorted HDPE Cans',
      status: 'closed',
      sealedHidden: false,
      bidCount: 2,
      hasTopTie: true,
      bids: [
        {
          'id': 'bid-1',
          'auction_id': 'auc-closed',
          'recycler_user_id': 'user-r1',
          'recycler_profile_id': 'prof-1',
          'recycler_name': 'GreenCycle',
          'facility_name': 'GreenCycle Pune',
          'facility_city': 'Pune',
          'facility_verified': true,
          'doorstep_pickup': true,
          'bid_amount_total': '1250.00',
          'bid_rate_per_unit': '41.67',
          'conditions_note': 'Instant UPI',
          'pickup_window': '9 AM - 12 PM',
          'revision_number': 1,
          'status': 'submitted',
          'rank': 1,
          'is_tied_top': true,
          'is_tied_with_another': true,
          'submitted_at': '2026-12-20T09:00:00Z',
          'updated_at': '2026-12-20T09:00:00Z',
        },
      ],
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/recyclers/me')) {
          return http.Response(
            jsonEncode({
              'id': 'prof-rec',
              'user_id': 'user-recycler',
              'facility_name': 'GreenCycle Plant',
              'accepted_categories': ['plastic'],
              'is_verified': true,
              'verification_status': 'verified',
              'doorstep_pickup': true,
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    AuctionService.instance.setHttpClientForTest(
      MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/auctions')) {
          return http.Response(jsonEncode([openAuc, closedAuc]), 200);
        }
        if (path.endsWith('/auctions/auc-open')) {
          return http.Response(jsonEncode(openAuc), 200);
        }
        if (path.endsWith('/auctions/auc-closed')) {
          return http.Response(jsonEncode(closedAuc), 200);
        }
        if (path.endsWith('/auctions/my-awards')) {
          return http.Response(
            jsonEncode({
              'seller_awards': [],
              'recycler_awards': [],
              'contributor_payouts': [],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    // 1440px Desktop
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AuctionsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Clean PET Bottles Bundle'), findsWidgets);
    expect(find.textContaining('Confidential Sealed Bidding Active'), findsOneWidget);
    expect(find.text('New Auction'), findsOneWidget);

    // Inspect closed auction and see Top Tie Comparison & Select Winner CTA
    await tester.tap(find.text('Sorted HDPE Cans').first);
    await tester.pumpAndSettle();
    expect(find.text('Offer Comparison'), findsOneWidget);
    expect(find.text('TOP TIE DETECTED'), findsOneWidget);
    expect(find.text('Select Winner & Award'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 390px Mobile responsiveness check
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('Scrap Auctions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Verified Recycler browses marketplace without New Auction CTA and opens Sealed Bid modal',
      (tester) async {
    await _signInWithRole('recycler', 'GreenCycle Plant');

    final collectiveOpen = _auctionJson(
      id: 'auc-col',
      code: 'AUC-COL1',
      kind: 'collective',
      sellerId: 'user-kabadiwala',
      title: 'Collective High-Grade HDPE',
      status: 'open',
      sealedHidden: true,
      bidCount: 1,
      myBid: {
        'id': 'bid-rec',
        'auction_id': 'auc-col',
        'recycler_user_id': 'user-recycler',
        'recycler_profile_id': 'prof-rec',
        'recycler_name': 'GreenCycle Plant',
        'facility_name': 'GreenCycle Plant',
        'facility_city': 'Pune',
        'facility_verified': true,
        'doorstep_pickup': true,
        'bid_amount_total': '1100.00',
        'bid_rate_per_unit': '36.67',
        'conditions_note': 'Cash on weighbridge',
        'pickup_window': 'Afternoon',
        'revision_number': 1,
        'status': 'submitted',
        'is_tied_top': false,
        'is_tied_with_another': false,
        'submitted_at': '2026-12-20T09:00:00Z',
        'updated_at': '2026-12-20T09:00:00Z',
      },
    );

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/recyclers/me')) {
          return http.Response(
            jsonEncode({
              'id': 'prof-rec',
              'user_id': 'user-recycler',
              'facility_name': 'GreenCycle Plant',
              'accepted_categories': ['plastic'],
              'is_verified': true,
              'verification_status': 'verified',
              'doorstep_pickup': true,
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    AuctionService.instance.setHttpClientForTest(
      MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/auctions')) {
          return http.Response(jsonEncode([collectiveOpen]), 200);
        }
        if (path.endsWith('/auctions/auc-col')) {
          return http.Response(jsonEncode(collectiveOpen), 200);
        }
        if (path.endsWith('/auctions/my-awards')) {
          return http.Response(
            jsonEncode({
              'seller_awards': [],
              'recycler_awards': [],
              'contributor_payouts': [],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AuctionsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('New Auction'), findsNothing);
    expect(find.textContaining('My Sealed Bid: ₹1100.00'), findsOneWidget);
    expect(find.text('Revise Bid'), findsOneWidget);

    await tester.tap(find.text('Revise Bid'));
    await tester.pumpAndSettle();
    expect(find.text('Revise Sealed Bid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Collector views collective contributor payout statements in Awards & Payouts tab',
      (tester) async {
    await _signInWithRole('kabadiwala', 'Suresh Collector');

    EcosystemService.instance.setHttpClientForTest(
      MockClient((req) async {
        if (req.url.path.endsWith('/recyclers/me')) {
          return http.Response(
            jsonEncode({
              'id': 'prof-rec',
              'user_id': 'user-recycler',
              'facility_name': 'GreenCycle Plant',
              'accepted_categories': ['plastic'],
              'is_verified': true,
              'verification_status': 'verified',
              'doorstep_pickup': true,
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    AuctionService.instance.setHttpClientForTest(
      MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/auctions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (path.endsWith('/auctions/my-awards')) {
          return http.Response(
            jsonEncode({
              'seller_awards': [],
              'recycler_awards': [],
              'contributor_payouts': [
                {
                  'id': 'pay-1',
                  'award_id': 'awd-1',
                  'auction_id': 'auc-1',
                  'scrap_pool_id': 'pool-1',
                  'collector_user_id': 'user-kabadiwala',
                  'collector_name': 'Suresh Collector',
                  'contributed_quantity': '20.000',
                  'share_percentage': '66.67',
                  'gross_allocated_amount': '666.67',
                  'paid_amount': '0.00',
                  'outstanding_amount': '666.67',
                  'payout_status': 'ready_for_distribution',
                  'created_at': '2026-12-20T10:00:00Z',
                  'updated_at': '2026-12-20T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AuctionsScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Awards & Payouts'));
    await tester.pumpAndSettle();
    expect(find.text('My Collective Payout Statements'), findsOneWidget);
    expect(find.textContaining('Share 66.67% • Allocated ₹666.67'), findsOneWidget);
    expect(find.text('READY FOR DISTRIBUTION'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
