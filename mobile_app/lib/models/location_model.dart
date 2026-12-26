/// User-owned saved location synchronized with backend /api/v1/locations.
class SavedLocationModel {
  final String id;
  final String userId;
  final String label;
  final String? addressLine;
  final String? area;
  final String? city;
  final double latitude;
  final double longitude;
  final bool isDefault;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const SavedLocationModel({
    required this.id,
    required this.userId,
    required this.label,
    this.addressLine,
    this.area,
    this.city,
    required this.latitude,
    required this.longitude,
    this.isDefault = false,
    this.createdAt,
    this.updatedAt,
  });

  String get shortSubtitle {
    final parts = [
      addressLine,
      area,
      city,
    ].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) {
      return '${latitude.toStringAsFixed(4)}, ${longitude.toStringAsFixed(4)}';
    }
    return parts.join(', ');
  }

  factory SavedLocationModel.fromJson(Map<String, dynamic> json) {
    return SavedLocationModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      label: (json['label'] ?? 'Saved Location').toString(),
      addressLine: json['address_line'] as String?,
      area: json['area'] as String?,
      city: json['city'] as String?,
      latitude: ((json['latitude'] as num?) ?? 0).toDouble(),
      longitude: ((json['longitude'] as num?) ?? 0).toDouble(),
      isDefault: (json['is_default'] as bool?) ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }
}

/// Privacy-safe marker representation derived from authorized backend fields.
class KabadiMapMarkerData {
  final String id;
  final String title;
  final String? subtitle;
  final String roleTag;
  final double? latitude;
  final double? longitude;
  final double? approxLatitude;
  final double? approxLongitude;
  final String locationPrecision;
  final double? distanceKm;
  final int? sequenceNumber;

  const KabadiMapMarkerData({
    required this.id,
    required this.title,
    this.subtitle,
    this.roleTag = 'location',
    this.latitude,
    this.longitude,
    this.approxLatitude,
    this.approxLongitude,
    this.locationPrecision = 'none',
    this.distanceKm,
    this.sequenceNumber,
  });

  bool get isApproximate =>
      locationPrecision == 'approximate_area' && !hasExactCoordinates;

  bool get hasExactCoordinates =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite;

  bool get hasApproxCoordinates =>
      approxLatitude != null &&
      approxLongitude != null &&
      approxLatitude!.isFinite &&
      approxLongitude!.isFinite;

  double? get displayLatitude =>
      hasExactCoordinates ? latitude : (hasApproxCoordinates ? approxLatitude : null);

  double? get displayLongitude =>
      hasExactCoordinates ? longitude : (hasApproxCoordinates ? approxLongitude : null);

  bool get hasRenderableCoordinates =>
      displayLatitude != null && displayLongitude != null;

  String get precisionLabel {
    if (hasExactCoordinates) {
      if (roleTag == 'recycler') return 'Verified facility coordinates';
      return 'Exact location';
    }
    if (hasApproxCoordinates) {
      return 'Approximate pickup area';
    }
    return 'Coordinates unavailable';
  }
}
