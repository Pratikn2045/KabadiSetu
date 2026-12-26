import 'dart:async';

import 'package:geolocator/geolocator.dart';

enum DeviceLocationStatus {
  granted,
  denied,
  permanentlyDenied,
  serviceDisabled,
  unavailable,
}

class DeviceLocationResult {
  final DeviceLocationStatus status;
  final double? latitude;
  final double? longitude;
  final String? message;

  const DeviceLocationResult({
    required this.status,
    this.latitude,
    this.longitude,
    this.message,
  });

  bool get hasCoordinates =>
      status == DeviceLocationStatus.granted &&
      latitude != null &&
      longitude != null;
}

/// Abstract device location lookup so tests can stub permission & GPS states cleanly.
abstract class DeviceLocationProvider {
  Future<DeviceLocationResult> fetchCurrentPosition();
}

/// Foreground-only on-demand GPS/browser location helper (never background tracking).
class GeolocatorDeviceLocationProvider implements DeviceLocationProvider {
  const GeolocatorDeviceLocationProvider();

  @override
  Future<DeviceLocationResult> fetchCurrentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const DeviceLocationResult(
          status: DeviceLocationStatus.serviceDisabled,
          message:
              'Location services are turned off. Enable GPS or enter coordinates/tap the map manually.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return const DeviceLocationResult(
          status: DeviceLocationStatus.denied,
          message:
              'Location permission was denied. You can still pick a spot on the map or enter coordinates manually.',
        );
      }
      if (permission == LocationPermission.deniedForever) {
        return const DeviceLocationResult(
          status: DeviceLocationStatus.permanentlyDenied,
          message:
              'Location permission is permanently denied in device settings. Select a location on the map or enter coordinates manually.',
        );
      }

      Position pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } on TimeoutException {
        // Retry indoors/urban canyons using medium accuracy (fused Wi-Fi/cell/GPS)
        // before declaring a GPS lookup timeout.
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 10),
          ),
        );
      }
      return DeviceLocationResult(
        status: DeviceLocationStatus.granted,
        latitude: double.parse(pos.latitude.toStringAsFixed(6)),
        longitude: double.parse(pos.longitude.toStringAsFixed(6)),
      );
    } on TimeoutException {
      return const DeviceLocationResult(
        status: DeviceLocationStatus.unavailable,
        message:
            'GPS lookup timed out. Tap the map or enter coordinates manually.',
      );
    } catch (_) {
      return const DeviceLocationResult(
        status: DeviceLocationStatus.unavailable,
        message:
            'Device location is unavailable on this browser or device. Pick a spot on the map or enter coordinates manually.',
      );
    }
  }
}
