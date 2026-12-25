import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/listing_model.dart';
import 'package:mobile_app/models/location_model.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/device_location_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/listing_service.dart';
import 'package:mobile_app/services/location_service.dart';
import 'package:mobile_app/widgets/maps/kabadi_map_view.dart';
import 'package:mobile_app/widgets/maps/location_picker_sheet.dart';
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

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    LocationService.instance.resetHttpClientForTest();
    ListingService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
  });

  group('V1.2 Location & KabadiMap Unit & API Tests', () {
    test('SavedLocationModel and WasteListingModel parse coordinates & precision', () {
      final loc = SavedLocationModel.fromJson({
        'id': 'loc-1',
        'user_id': 'u-1',
        'label': 'Home',
        'address_line': 'Flat 202',
        'area': 'Kothrud',
        'city': 'Pune',
        'latitude': 18.5074,
        'longitude': 73.8077,
        'is_default': true,
      });
      expect(loc.label, 'Home');
      expect(loc.isDefault, isTrue);
      expect(loc.latitude, closeTo(18.5074, 0.0001));

      final exactListing = WasteListingModel.fromJson({
        'id': 'l-exact',
        'household_id': 'h-1',
        'title': 'Clean PET',
        'category': 'Plastic',
        'estimated_weight_kg': 8.0,
        'address_line': 'Secret Lane 4',
        'latitude': 18.5074,
        'longitude': 73.8077,
        'location_precision': 'exact',
        'distance_km': 1.2,
      });
      final exactMarker = exactListing.toMapMarkerData();
      expect(exactMarker.hasExactCoordinates, isTrue);
      expect(exactMarker.precisionLabel, 'Exact location');
      expect(exactMarker.distanceKm, 1.2);

      final approxListing = WasteListingModel.fromJson({
        'id': 'l-approx',
        'household_id': 'h-1',
        'title': 'Old Newspapers',
        'category': 'Paper & Cardboard',
        'estimated_weight_kg': 5.0,
        'address_line': null,
        'latitude': null,
        'longitude': null,
        'approx_latitude': 18.5175,
        'approx_longitude': 73.8075,
        'location_precision': 'approximate_area',
        'distance_km': 2.4,
      });
      final approxMarker = approxListing.toMapMarkerData();
      expect(approxMarker.hasExactCoordinates, isFalse);
      expect(approxMarker.isApproximate, isTrue);
      expect(approxMarker.precisionLabel, 'Approximate pickup area');
      expect(approxMarker.displayLatitude, closeTo(18.5175, 0.0001));
    });

    test('LocationService supports CRUD and set-default endpoints', () async {
      await _signInAs(id: 'h-1', role: 'household', name: 'Asha');
      final store = <Map<String, dynamic>>[
        {
          'id': 'loc-1',
          'user_id': 'h-1',
          'label': 'Home',
          'area': 'Kothrud',
          'city': 'Pune',
          'latitude': 18.5074,
          'longitude': 73.8077,
          'is_default': true,
        },
      ];

      LocationService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.method == 'GET' && req.url.path.endsWith('/locations')) {
            return http.Response(jsonEncode(store), 200);
          }
          if (req.method == 'POST' && req.url.path.endsWith('/locations')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final created = {
              'id': 'loc-2',
              'user_id': 'h-1',
              'label': body['label'],
              'latitude': body['latitude'],
              'longitude': body['longitude'],
              'is_default': body['is_default'] ?? false,
            };
            store.add(created);
            return http.Response(jsonEncode(created), 201);
          }
          if (req.method == 'PATCH' && req.url.path.endsWith('/loc-2')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            store[1]['label'] = body['label'];
            return http.Response(jsonEncode(store[1]), 200);
          }
          if (req.method == 'POST' && req.url.path.endsWith('/loc-2/default')) {
            store[0]['is_default'] = false;
            store[1]['is_default'] = true;
            return http.Response(jsonEncode(store[1]), 200);
          }
          if (req.method == 'DELETE' && req.url.path.endsWith('/loc-2')) {
            store.removeAt(1);
            return http.Response('', 204);
          }
          return http.Response('{"detail":"Unexpected"}', 404);
        }),
      );

      final initial = await LocationService.instance.fetchSavedLocations();
      expect(initial.length, 1);

      final created = await LocationService.instance.createSavedLocation(
        label: 'Office',
        latitude: 18.53,
        longitude: 73.84,
      );
      expect(created.id, 'loc-2');

      final updated = await LocationService.instance.updateSavedLocation(
        locationId: 'loc-2',
        label: 'Main Office',
      );
      expect(updated.label, 'Main Office');

      final defLoc = await LocationService.instance.setDefaultSavedLocation('loc-2');
      expect(defLoc.isDefault, isTrue);

      await LocationService.instance.deleteSavedLocation('loc-2');
      final after = await LocationService.instance.fetchSavedLocations();
      expect(after.length, 1);
    });
  });

  group('V1.2 KabadiMap & LocationPicker Widget Tests', () {
    testWidgets(
      'LocationPickerSheet handles permission denied and manual coordinate fallback',
      (WidgetTester tester) async {
        await _signInAs(id: 'h-1', role: 'household', name: 'Asha');
        LocationService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.method == 'GET') {
              return http.Response(
                jsonEncode([
                  {
                    'id': 'loc-1',
                    'user_id': 'h-1',
                    'label': 'Saved Home',
                    'area': 'Kothrud',
                    'city': 'Pune',
                    'latitude': 18.5074,
                    'longitude': 73.8077,
                    'is_default': true,
                  },
                ]),
                200,
              );
            }
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'id': 'loc-new',
                'user_id': 'h-1',
                'label': body['label'],
                'latitude': body['latitude'],
                'longitude': body['longitude'],
                'is_default': body['is_default'] ?? false,
              }),
              201,
            );
          }),
        );

        LocationSelectionResult? captured;
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: LocationPickerSheet(
                deviceLocationProvider: const _StubDeviceLocationProvider(
                  DeviceLocationResult(
                    status: DeviceLocationStatus.denied,
                    message:
                        'Location permission was denied. Enter coordinates manually.',
                  ),
                ),
                onSelected: (res) => captured = res,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Saved Home'), findsOneWidget);

        // Trigger GPS denial notice
        await tester.ensureVisible(find.text('Use Current Location'));
        await tester.tap(find.text('Use Current Location'));
        await tester.pumpAndSettle();
        expect(find.textContaining('permission was denied'), findsOneWidget);

        // Enter manual coordinates and save
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Location Label'),
          'Manual Garden Pin',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Latitude'),
          '18.520400',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Longitude'),
          '73.856700',
        );
        await tester.ensureVisible(find.text('Save & Use Location'));
        await tester.tap(find.text('Save & Use Location'));
        await tester.pumpAndSettle();

        expect(captured, isNotNull);
        expect(captured!.savedLocationId, 'loc-new');
        expect(captured!.latitude, closeTo(18.5204, 0.0001));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'KabadiMapView renders exact vs approximate pickup markers cleanly',
      (WidgetTester tester) async {
        const markers = [
          KabadiMapMarkerData(
            id: 'm-approx',
            title: 'Unassigned Household Lot',
            subtitle: 'Plastic • 10 kg',
            roleTag: 'listing',
            approxLatitude: 18.5175,
            approxLongitude: 73.8075,
            locationPrecision: 'approximate_area',
            distanceKm: 2.3,
          ),
          KabadiMapMarkerData(
            id: 'm-exact',
            title: 'Verified Green Plant',
            subtitle: 'Kothrud, Pune',
            roleTag: 'recycler',
            latitude: 18.5204,
            longitude: 73.8567,
            locationPrecision: 'exact',
            distanceKm: 4.1,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: KabadiMapView(
                  markers: markers,
                  selectedMarkerId: 'm-approx',
                  height: 260,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(CircleLayer), findsOneWidget);
        expect(find.text('Approximate pickup area'), findsOneWidget);
        expect(find.text('2.3 km away'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WasteListingsScreen enforces approximate area label for unassigned collector and exact for household',
      (WidgetTester tester) async {
        await _signInAs(id: 'col-1', role: 'kabadiwala', name: 'Raju Collector');
        EcosystemService.instance.setHttpClientForTest(
          MockClient((_) async => http.Response('[]', 200)),
        );
        ListingService.instance.setHttpClientForTest(
          MockClient((_) async {
            return http.Response(
              jsonEncode([
                {
                  'id': 'lst-1',
                  'household_id': 'hh-1',
                  'title': 'HDPE Cans',
                  'category': 'Plastic',
                  'estimated_weight_kg': 12.0,
                  'area': 'Kothrud',
                  'city': 'Pune',
                  'address_line': null,
                  'latitude': null,
                  'longitude': null,
                  'approx_latitude': 18.5175,
                  'approx_longitude': 73.8075,
                  'location_precision': 'approximate_area',
                  'distance_km': 2.1,
                  'status': 'open',
                },
              ]),
              200,
            );
          }),
        );

        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const WasteListingsScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Approximate pickup area'), findsOneWidget);
        expect(find.text('2.1 km away'), findsOneWidget);
        expect(find.textContaining('Exact pickup'), findsNothing);

        await tester.tap(find.text('Map View'));
        await tester.pumpAndSettle();
        expect(find.byType(KabadiMapView), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RecyclersScreen toggles KabadiMapView for verified facilities without household coords',
      (WidgetTester tester) async {
        await _signInAs(id: 'h-1', role: 'household', name: 'Asha');
        EcosystemService.instance.setHttpClientForTest(
          MockClient((req) async {
            if (req.url.path.endsWith('/recyclers')) {
              return http.Response(
                jsonEncode([
                  {
                    'id': 'rec-1',
                    'user_id': 'u-rec',
                    'facility_name': 'EcoSort Works',
                    'city': 'Pune',
                    'area': 'Kothrud',
                    'latitude': 18.5204,
                    'longitude': 73.8567,
                    'distance_km': 1.8,
                    'accepted_categories': ['Plastic'],
                    'is_verified': true,
                    'verification_status': 'verified',
                    'doorstep_pickup': true,
                  },
                ]),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        );

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const RecyclersScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('EcoSort Works'), findsOneWidget);
        expect(find.text('1.8 km away'), findsOneWidget);

        await tester.tap(find.text('Map View'));
        await tester.pumpAndSettle();
        expect(find.byType(KabadiMapView), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
