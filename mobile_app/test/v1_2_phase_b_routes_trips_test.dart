import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/models/route_trip_models.dart';
import 'package:mobile_app/screens/admin/admin_dashboard_screen.dart';
import 'package:mobile_app/screens/collector_routes/collector_route_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/device_location_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/route_trip_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubDeviceLocationProvider implements DeviceLocationProvider {
  final DeviceLocationResult result;
  const _StubDeviceLocationProvider(this.result);

  @override
  Future<DeviceLocationResult> fetchCurrentPosition() async => result;
}

Future<void> _signInAs({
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

Map<String, dynamic> _sampleRouteJson({
  List<String> order = const ['stop-1', 'stop-2'],
  String status = 'planned',
}) {
  final stopsById = <String, Map<String, dynamic>>{
    'stop-1': {
      'id': 'stop-1',
      'route_id': 'route-1',
      'pickup_id': 'pickup-1',
      'sequence_order': order.indexOf('stop-1') + 1,
      'status': 'pending',
      'listing_id': 'list-1',
      'listing_title': 'Household Plastic Lot A',
      'listing_category': 'plastic',
      'estimated_weight_kg': 12.0,
      'address_line': '10 MG Road',
      'area': 'Kothrud',
      'city': 'Pune',
      'latitude': 18.5074,
      'longitude': 73.8077,
      'has_coordinates': true,
      'pickup_status': 'assigned',
      'distance_from_prev_km': order.first == 'stop-1' ? null : 2.4,
      'updated_at': '2026-12-26T09:00:00Z',
    },
    'stop-2': {
      'id': 'stop-2',
      'route_id': 'route-1',
      'pickup_id': 'pickup-2',
      'sequence_order': order.indexOf('stop-2') + 1,
      'status': 'pending',
      'listing_id': 'list-2',
      'listing_title': 'Household Paper Bundle B',
      'listing_category': 'paper',
      'estimated_weight_kg': 8.5,
      'address_line': '24 Karve Nagar',
      'area': 'Karve Nagar',
      'city': 'Pune',
      'latitude': 18.4900,
      'longitude': 73.8200,
      'has_coordinates': true,
      'pickup_status': 'accepted',
      'distance_from_prev_km': order.first == 'stop-2' ? null : 2.4,
      'updated_at': '2026-12-26T09:00:00Z',
    },
  };
  return {
    'id': 'route-1',
    'collector_id': 'col-1',
    'title': 'Pune Morning Run',
    'route_date': '2026-12-26',
    'status': status,
    'optimization_mode': 'haversine_nn_2opt',
    'distance_label': 'Estimated straight-line distance',
    'estimated_distance_km': 4.8,
    'start_latitude': 18.5204,
    'start_longitude': 73.8567,
    'total_stops': 2,
    'completed_stops': 0,
    'stops': order.map((id) => stopsById[id]!).toList(),
    'created_at': '2026-12-26T08:30:00Z',
    'updated_at': '2026-12-26T09:00:00Z',
  };
}

Map<String, dynamic> _sampleTripJson({
  required String status,
  int pings = 1,
}) {
  final isEnded = status == 'stopped' || status == 'completed';
  return {
    'id': 'trip-1',
    'collector_id': 'col-1',
    'route_id': 'route-1',
    'status': status,
    'tracking_scope': 'foreground_only',
    'started_at': '2026-12-26T09:05:00Z',
    'last_ping_at': isEnded ? null : '2026-12-26T09:06:00Z',
    'last_latitude': isEnded ? null : 18.5080,
    'last_longitude': isEnded ? null : 73.8080,
    'points_retained_count': pings,
    'created_at': '2026-12-26T09:05:00Z',
    'updated_at': '2026-12-26T09:06:00Z',
  };
}

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    RouteTripService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
  });

  group('Phase B Models & Service API', () {
    test('parses route, active trip, coarse household tracking, and admin overview JSON', () {
      final route = CollectorRouteModel.fromJson(_sampleRouteJson());
      expect(route.title, 'Pune Morning Run');
      expect(route.distanceLabel, 'Estimated straight-line distance');
      expect(route.stops.length, 2);
      expect(route.stops.first.sequenceOrder, 1);

      final tracking = HouseholdPickupTrackingModel.fromJson({
        'pickup_id': 'pickup-1',
        'pickup_status': 'assigned',
        'tracking_status': 'approaching',
        'tracking_active': true,
        'approx_latitude': 18.51,
        'approx_longitude': 73.81,
        'approx_distance_km': 0.8,
        'location_precision': 'approximate_area',
        'privacy_note':
            'Approximate collector area shown only during active trip for your assigned pickup.',
        'last_updated_at': '2026-12-26T09:06:00Z',
      });
      expect(tracking.trackingStatus, 'approaching');
      expect(tracking.trackingActive, isTrue);
      expect(tracking.approxDistanceKm, 0.8);
      final marker = tracking.toApproxMapMarkerData();
      expect(marker, isNotNull);
      expect(marker!.locationPrecision, 'approximate_area');

      final overview = AdminTripsOverviewModel.fromJson({
        'active_trip_count': 2,
        'paused_trip_count': 1,
        'trips': [
          {
            'trip_id': 'trip-1',
            'collector_user_id': 'col-1',
            'collector_name': 'Ramesh Collector',
            'route_id': 'route-1',
            'route_title': 'Pune Morning Run',
            'status': 'active',
            'started_at': '2026-12-26T09:05:00Z',
            'last_ping_at': '2026-12-26T09:06:00Z',
            'completed_stops': 1,
            'total_stops': 3,
          },
        ],
      });
      expect(overview.activeTripCount, 2);
      expect(overview.pausedTripCount, 1);
      expect(overview.trips.single.collectorName, 'Ramesh Collector');
    });
  });

  group('Phase B CollectorRouteScreen UI & Lifecycle', () {
    testWidgets('renders mobile (390px) and desktop (1440px), supports manual reorder, optimize & active trip lifecycle', (tester) async {
      await _signInAs(id: 'col-1', role: 'kabadiwala', name: 'Ramesh Collector');

      var currentOrder = <String>['stop-1', 'stop-2'];
      String? tripStatus;
      int pingCount = 0;
      bool optimizedCalled = false;
      bool reorderedCalled = false;

      RouteTripService.instance.setHttpClientForTest(
        MockClient((req) async {
          final path = req.url.path;
          if (req.method == 'GET' && path.endsWith('/routes/eligible-pickups')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (req.method == 'GET' && path.endsWith('/routes')) {
            return http.Response(
              jsonEncode([
                _sampleRouteJson(
                  order: currentOrder,
                  status: tripStatus == 'active' ? 'in_progress' : 'planned',
                ),
              ]),
              200,
            );
          }
          if (req.method == 'GET' && path.endsWith('/trips/current')) {
            if (tripStatus == null ||
                tripStatus == 'stopped' ||
                tripStatus == 'completed') {
              return http.Response(
                jsonEncode({'has_active_trip': false, 'trip': null, 'route': null, 'progress': null}),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'has_active_trip': true,
                'trip': _sampleTripJson(status: tripStatus!, pings: pingCount),
                'route': _sampleRouteJson(
                  order: currentOrder,
                  status: 'in_progress',
                ),
                'progress': {
                  'total_stops': 2,
                  'completed_stops': 0,
                  'pending_stops': 2,
                  'current_stop': _sampleRouteJson(order: currentOrder)['stops'][0],
                  'next_stop': _sampleRouteJson(order: currentOrder)['stops'][1],
                },
              }),
              200,
            );
          }
          if (req.method == 'PATCH' && path.endsWith('/routes/route-1/reorder')) {
            reorderedCalled = true;
            currentOrder = ['stop-2', 'stop-1'];
            return http.Response(
              jsonEncode(_sampleRouteJson(order: currentOrder)),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/routes/route-1/optimize')) {
            optimizedCalled = true;
            currentOrder = ['stop-1', 'stop-2'];
            return http.Response(
              jsonEncode(_sampleRouteJson(order: currentOrder)),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/start')) {
            tripStatus = 'active';
            pingCount = 0;
            return http.Response(
              jsonEncode({
                'has_active_trip': true,
                'trip': _sampleTripJson(status: 'active', pings: 0),
                'route': _sampleRouteJson(
                  order: currentOrder,
                  status: 'in_progress',
                ),
                'progress': {
                  'total_stops': 2,
                  'completed_stops': 0,
                  'pending_stops': 2,
                },
              }),
              201,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/trip-1/ping')) {
            pingCount += 1;
            return http.Response(
              jsonEncode(_sampleTripJson(status: 'active', pings: pingCount)),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/trip-1/pause')) {
            tripStatus = 'paused';
            return http.Response(
              jsonEncode(_sampleTripJson(status: 'paused', pings: pingCount)),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/trip-1/resume')) {
            tripStatus = 'active';
            return http.Response(
              jsonEncode(_sampleTripJson(status: 'active', pings: pingCount)),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/trip-1/stop')) {
            tripStatus = 'stopped';
            return http.Response(
              jsonEncode(_sampleTripJson(status: 'stopped', pings: pingCount)),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/trip-1/complete')) {
            tripStatus = 'completed';
            return http.Response(
              jsonEncode(_sampleTripJson(status: 'completed', pings: pingCount)),
              200,
            );
          }
          return http.Response(jsonEncode({'detail': 'Not found: $path'}), 404);
        }),
      );

      final errors = <FlutterErrorDetails>[];
      final oldHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(details);
      };

      try {
        // Test mobile viewport first
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          const MaterialApp(
            home: CollectorRouteScreen(
              enableForegroundTimer: false,
              deviceLocationProvider: _StubDeviceLocationProvider(
                DeviceLocationResult(
                  status: DeviceLocationStatus.granted,
                  latitude: 18.5082,
                  longitude: 73.8082,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Estimated straight-line distance'), findsOneWidget);
        expect(find.text('Household Plastic Lot A'), findsOneWidget);
        expect(find.text('Active Trip GPS: Idle'), findsOneWidget);

        // Switch to desktop width 1440x900
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pumpAndSettle();

        // Manual reorder via Move Down button on first stop
        await tester.ensureVisible(find.text('Move Down').first);
        await tester.tap(find.text('Move Down').first);
        await tester.pumpAndSettle();
        expect(reorderedCalled, isTrue);

        // Optimize Route
        await tester.ensureVisible(find.text('Optimize Route'));
        await tester.tap(find.text('Optimize Route'));
        await tester.pumpAndSettle();
        expect(optimizedCalled, isTrue);

        // Start Trip -> Foreground Tracking Active + auto initial GPS ping
        await tester.drag(find.byType(ListView), const Offset(0, 600));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Start Trip').first);
        await tester.pumpAndSettle();
        expect(find.text('Foreground Tracking Active'), findsOneWidget);
        expect(pingCount, greaterThanOrEqualTo(1));

        // Pause -> Resume -> Complete Trip
        await tester.tap(find.text('Pause'));
        await tester.pumpAndSettle();
        expect(find.text('Trip Tracking Paused'), findsOneWidget);

        await tester.tap(find.text('Resume Tracking'));
        await tester.pumpAndSettle();
        expect(find.text('Foreground Tracking Active'), findsOneWidget);

        await tester.tap(find.text('Complete Trip'));
        await tester.pumpAndSettle();
        expect(find.text('Active Trip GPS: Idle'), findsOneWidget);

        expect(errors, isEmpty);
      } finally {
        FlutterError.onError = oldHandler;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });

    testWidgets('handles denied GPS permission cleanly without blocking route management', (tester) async {
      await _signInAs(id: 'col-1', role: 'kabadiwala', name: 'Ramesh Collector');
      var tripActive = false;

      RouteTripService.instance.setHttpClientForTest(
        MockClient((req) async {
          final path = req.url.path;
          if (req.method == 'GET' && path.endsWith('/routes/eligible-pickups')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (req.method == 'GET' && path.endsWith('/routes')) {
            return http.Response(jsonEncode([_sampleRouteJson()]), 200);
          }
          if (req.method == 'GET' && path.endsWith('/trips/current')) {
            return http.Response(
              jsonEncode(
                tripActive
                    ? {
                        'has_active_trip': true,
                        'trip': _sampleTripJson(status: 'active', pings: 0),
                        'route': _sampleRouteJson(status: 'in_progress'),
                        'progress': {'total_stops': 2, 'completed_stops': 0, 'pending_stops': 2},
                      }
                    : {'has_active_trip': false, 'trip': null, 'route': null, 'progress': null},
              ),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/trips/start')) {
            tripActive = true;
            return http.Response(
              jsonEncode({
                'has_active_trip': true,
                'trip': _sampleTripJson(status: 'active', pings: 0),
                'route': _sampleRouteJson(status: 'in_progress'),
                'progress': {'total_stops': 2, 'completed_stops': 0, 'pending_stops': 2},
              }),
              201,
            );
          }
          return http.Response(jsonEncode({}), 200);
        }),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: CollectorRouteScreen(
            enableForegroundTimer: false,
            deviceLocationProvider: _StubDeviceLocationProvider(
              DeviceLocationResult(
                status: DeviceLocationStatus.denied,
                message: 'Location permission was denied. You can still manage stops manually.',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start Trip').first);
      await tester.pumpAndSettle();

      expect(find.text('Foreground Tracking Active'), findsOneWidget);
      expect(
        find.textContaining('GPS permission denied'),
        findsOneWidget,
      );
      // Stop cards remain operable manually
      expect(find.text('Complete Stop'), findsWidgets);
    });

    testWidgets('blocks Recycler role from opening Collector Route Planner', (tester) async {
      await _signInAs(id: 'rec-1', role: 'recycler', name: 'GreenCycle Mill');

      await tester.pumpWidget(
        const MaterialApp(
          home: CollectorRouteScreen(enableForegroundTimer: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Route Planning and Active Trip GPS are available only to Collector accounts.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Phase B Household Privacy-Preserving Tracking & Admin Operational Visibility', () {
    testWidgets('Household opens Live Trip Status dialog without exposing exact collector coordinates', (tester) async {
      await _signInAs(id: 'hh-1', role: 'household', name: 'Asha Household');

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/pickups')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'pickup-1',
                  'listing_id': 'list-1',
                  'household_id': 'hh-1',
                  'collector_id': 'col-1',
                  'status': 'assigned',
                  'listing_title': 'Household Plastic Lot A',
                  'listing_category': 'plastic',
                  'collector_handover_confirmed': false,
                  'household_handover_confirmed': false,
                  'status_history': [],
                  'created_at': '2026-12-26T08:00:00Z',
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/transactions')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response(jsonEncode({}), 200);
        }),
      );

      RouteTripService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/trips/pickups/pickup-1/status')) {
            return http.Response(
              jsonEncode({
                'pickup_id': 'pickup-1',
                'pickup_status': 'assigned',
                'tracking_status': 'approaching',
                'tracking_active': true,
                'approx_latitude': 18.51,
                'approx_longitude': 73.81,
                'approx_distance_km': 0.8,
                'location_precision': 'approximate_area',
                'privacy_note':
                    'Approximate collector area shown only during active trip for your assigned pickup.',
                'last_updated_at': '2026-12-26T09:06:00Z',
              }),
              200,
            );
          }
          return http.Response(jsonEncode({}), 404);
        }),
      );

      await tester.pumpWidget(
        const MaterialApp(home: PickupsScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Live Trip Status'), findsOneWidget);
      await tester.tap(find.text('Live Trip Status'));
      await tester.pumpAndSettle();

      expect(find.text('Live Collector Trip Status'), findsOneWidget);
      expect(find.text('APPROACHING'), findsOneWidget);
      expect(find.text('~0.8 km away'), findsOneWidget);
      expect(
        find.textContaining('Approximate collector area shown only during active trip'),
        findsOneWidget,
      );
      expect(find.text('Refresh Status'), findsOneWidget);
    });

    testWidgets('Admin Pickups tab shows restricted Active Collector Trips operational overview', (tester) async {
      await _signInAs(id: 'adm-1', role: 'admin', name: 'Platform Admin');

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/analytics/summary')) {
            return http.Response(
              jsonEncode({
                'scope': 'global',
                'total_listings': 1,
                'open_listings': 1,
                'total_pickups': 1,
                'completed_pickups': 0,
                'total_transactions': 0,
                'total_verified_weight_kg': 0.0,
                'total_transaction_amount_inr': 0.0,
                'estimated_co2_saved_kg': 0.0,
                'total_scrap_dna_passports': 0,
                'verified_recyclers_count': 1,
              }),
              200,
            );
          }
          if (p.endsWith('/valuation/rates')) {
            return http.Response(jsonEncode({'materials': []}), 200);
          }
          if (p.endsWith('/admin/users') ||
              p.endsWith('/recyclers') ||
              p.endsWith('/admin/listings') ||
              p.endsWith('/admin/transactions') ||
              p.endsWith('/pickups') ||
              p.endsWith('/admin/audit-logs')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );

      RouteTripService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/trips/admin/overview')) {
            return http.Response(
              jsonEncode({
                'active_trip_count': 1,
                'paused_trip_count': 0,
                'trips': [
                  {
                    'trip_id': 'trip-1',
                    'collector_id': 'col-1',
                    'collector_name': 'Ramesh Collector',
                    'route_id': 'route-1',
                    'route_title': 'Pune Morning Run',
                    'status': 'active',
                    'started_at': '2026-12-26T09:05:00Z',
                    'last_ping_at': '2026-12-26T09:06:00Z',
                    'completed_stops': 1,
                    'total_stops': 2,
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({}), 404);
        }),
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      try {
        await tester.pumpWidget(const MaterialApp(home: AdminDashboardScreen()));
        await tester.pumpAndSettle();

        // Tap Pickups tab (index 5)
        await tester.ensureVisible(find.text('Pickups'));
        await tester.tap(find.text('Pickups'));
        await tester.pumpAndSettle();

        expect(
          find.text('Active Collector Trips (Operational Overview)'),
          findsOneWidget,
        );
        expect(find.text('Active trips: 1 • Paused trips: 0'), findsOneWidget);
        expect(
          find.textContaining('Ramesh Collector — Pune Morning Run'),
          findsOneWidget,
        );
      } finally {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });
  });
}
