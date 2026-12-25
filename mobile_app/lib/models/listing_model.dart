import 'location_model.dart';

/// Canonical waste listing lifecycle status values matching backend ListingStatus.
enum ListingStatus {
  draft,
  open,
  assigned,
  pickedUp,
  completed,
  cancelled,
}

extension ListingStatusExtension on ListingStatus {
  String get apiValue {
    switch (this) {
      case ListingStatus.draft:
        return 'draft';
      case ListingStatus.open:
        return 'open';
      case ListingStatus.assigned:
        return 'assigned';
      case ListingStatus.pickedUp:
        return 'picked_up';
      case ListingStatus.completed:
        return 'completed';
      case ListingStatus.cancelled:
        return 'cancelled';
    }
  }

  String get displayLabel {
    switch (this) {
      case ListingStatus.draft:
        return 'Draft';
      case ListingStatus.open:
        return 'Open';
      case ListingStatus.assigned:
        return 'Assigned';
      case ListingStatus.pickedUp:
        return 'Picked Up';
      case ListingStatus.completed:
        return 'Completed';
      case ListingStatus.cancelled:
        return 'Cancelled';
    }
  }

  bool get isEditable =>
      this == ListingStatus.draft || this == ListingStatus.open;

  static ListingStatus fromApi(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'draft':
        return ListingStatus.draft;
      case 'assigned':
        return ListingStatus.assigned;
      case 'picked_up':
        return ListingStatus.pickedUp;
      case 'completed':
        return ListingStatus.completed;
      case 'cancelled':
        return ListingStatus.cancelled;
      case 'open':
      default:
        return ListingStatus.open;
    }
  }
}

/// Household recyclable scrap listing synchronized with backend WasteListingOut.
class WasteListingModel {
  final String id;
  final String householdId;
  final String title;
  final String category;
  final double estimatedWeightKg;
  final String condition;
  final String? description;
  final String? city;
  final String? area;
  final String? addressLine;
  final double? latitude;
  final double? longitude;
  final double? approxLatitude;
  final double? approxLongitude;
  final String locationPrecision;
  final double? distanceKm;
  final String? preferredTimeSlot;
  final ListingStatus status;
  final String? assignedKabadiwalaId;
  final String? aiScanId;
  final String? imageUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const WasteListingModel({
    required this.id,
    required this.householdId,
    required this.title,
    required this.category,
    required this.estimatedWeightKg,
    this.condition = 'clean',
    this.description,
    this.city,
    this.area,
    this.addressLine,
    this.latitude,
    this.longitude,
    this.approxLatitude,
    this.approxLongitude,
    this.locationPrecision = 'none',
    this.distanceKm,
    this.preferredTimeSlot,
    this.status = ListingStatus.open,
    this.assignedKabadiwalaId,
    this.aiScanId,
    this.imageUrl,
    this.createdAt,
    this.updatedAt,
  });

  bool get hasRenderableCoordinates =>
      (latitude != null && longitude != null) ||
      (approxLatitude != null && approxLongitude != null);

  KabadiMapMarkerData toMapMarkerData({String roleTag = 'listing'}) {
    final areaCity = [
      area,
      city,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
    return KabadiMapMarkerData(
      id: id,
      title: title,
      subtitle:
          '${category} • ${estimatedWeightKg.toStringAsFixed(1)} kg${areaCity.isNotEmpty ? ' • $areaCity' : ''}',
      roleTag: roleTag,
      latitude: latitude,
      longitude: longitude,
      approxLatitude: approxLatitude,
      approxLongitude: approxLongitude,
      locationPrecision: locationPrecision,
      distanceKm: distanceKm,
    );
  }

  factory WasteListingModel.fromJson(Map<String, dynamic> json) {
    return WasteListingModel(
      id: (json['id'] ?? '').toString(),
      householdId: (json['household_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      estimatedWeightKg:
          ((json['estimated_weight_kg'] as num?) ?? 0).toDouble(),
      condition: (json['condition'] ?? 'clean').toString(),
      description: json['description'] as String?,
      city: json['city'] as String?,
      area: json['area'] as String?,
      addressLine: json['address_line'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      approxLatitude: (json['approx_latitude'] as num?)?.toDouble(),
      approxLongitude: (json['approx_longitude'] as num?)?.toDouble(),
      locationPrecision: (json['location_precision'] ?? 'none').toString(),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      preferredTimeSlot: json['preferred_time_slot'] as String?,
      status: ListingStatusExtension.fromApi(json['status'] as String?),
      assignedKabadiwalaId: json['assigned_kabadiwala_id'] as String?,
      aiScanId: json['ai_scan_id'] as String?,
      imageUrl: json['image_url'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }
}
