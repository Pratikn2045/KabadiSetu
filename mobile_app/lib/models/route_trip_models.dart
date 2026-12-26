import 'location_model.dart';

/// Collector pickup stop model synchronized with /api/v1/routes.
class RouteStopModel {
  final String id;
  final String routeId;
  final String pickupId;
  final String listingId;
  final int sequenceOrder;
  final String status;
  final String pickupStatus;
  final String? listingTitle;
  final String? listingCategory;
  final double? estimatedWeightKg;
  final String? scheduledWindow;
  final String? area;
  final String? city;
  final String? addressLine;
  final double? latitude;
  final double? longitude;
  final bool hasCoordinates;
  final double? distanceFromPrevKm;
  final DateTime? arrivedAt;
  final DateTime? completedAt;
  final DateTime? skippedAt;
  final String? notes;

  const RouteStopModel({
    required this.id,
    required this.routeId,
    required this.pickupId,
    required this.listingId,
    required this.sequenceOrder,
    required this.status,
    required this.pickupStatus,
    this.listingTitle,
    this.listingCategory,
    this.estimatedWeightKg,
    this.scheduledWindow,
    this.area,
    this.city,
    this.addressLine,
    this.latitude,
    this.longitude,
    this.hasCoordinates = false,
    this.distanceFromPrevKm,
    this.arrivedAt,
    this.completedAt,
    this.skippedAt,
    this.notes,
  });

  bool get isLocked =>
      status == 'completed' || status == 'skipped' || status == 'arrived';

  bool get isTerminal => status == 'completed' || status == 'skipped';

  KabadiMapMarkerData toMapMarkerData() {
    final areaCity = [
      area,
      city,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
    return KabadiMapMarkerData(
      id: id,
      title: '#$sequenceOrder ${listingTitle ?? 'Pickup Stop'}',
      subtitle:
          '${status.toUpperCase()}${areaCity.isNotEmpty ? ' • $areaCity' : ''}',
      roleTag: 'pickup',
      latitude: latitude,
      longitude: longitude,
      locationPrecision: hasCoordinates ? 'exact' : 'none',
      distanceKm: distanceFromPrevKm,
      sequenceNumber: sequenceOrder,
    );
  }

  factory RouteStopModel.fromJson(Map<String, dynamic> json) {
    return RouteStopModel(
      id: (json['id'] ?? '').toString(),
      routeId: (json['route_id'] ?? '').toString(),
      pickupId: (json['pickup_id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? '').toString(),
      sequenceOrder: (json['sequence_order'] as num?)?.toInt() ?? 1,
      status: (json['status'] ?? 'pending').toString(),
      pickupStatus: (json['pickup_status'] ?? 'assigned').toString(),
      listingTitle: json['listing_title'] as String?,
      listingCategory: json['listing_category'] as String?,
      estimatedWeightKg: (json['estimated_weight_kg'] as num?)?.toDouble(),
      scheduledWindow: json['scheduled_window'] as String?,
      area: json['area'] as String?,
      city: json['city'] as String?,
      addressLine: json['address_line'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      hasCoordinates: (json['has_coordinates'] as bool?) ?? false,
      distanceFromPrevKm: (json['distance_from_prev_km'] as num?)?.toDouble(),
      arrivedAt: json['arrived_at'] != null
          ? DateTime.tryParse(json['arrived_at'].toString())
          : null,
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
      skippedAt: json['skipped_at'] != null
          ? DateTime.tryParse(json['skipped_at'].toString())
          : null,
      notes: json['notes'] as String?,
    );
  }
}

class EligiblePickupModel {
  final String pickupId;
  final String listingId;
  final String? listingTitle;
  final String? listingCategory;
  final double? estimatedWeightKg;
  final String pickupStatus;
  final String? scheduledWindow;
  final String? area;
  final String? city;
  final String? addressLine;
  final double? latitude;
  final double? longitude;
  final bool hasCoordinates;
  final String? assignedRouteId;

  const EligiblePickupModel({
    required this.pickupId,
    required this.listingId,
    this.listingTitle,
    this.listingCategory,
    this.estimatedWeightKg,
    required this.pickupStatus,
    this.scheduledWindow,
    this.area,
    this.city,
    this.addressLine,
    this.latitude,
    this.longitude,
    this.hasCoordinates = false,
    this.assignedRouteId,
  });

  factory EligiblePickupModel.fromJson(Map<String, dynamic> json) {
    return EligiblePickupModel(
      pickupId: (json['pickup_id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? '').toString(),
      listingTitle: json['listing_title'] as String?,
      listingCategory: json['listing_category'] as String?,
      estimatedWeightKg: (json['estimated_weight_kg'] as num?)?.toDouble(),
      pickupStatus: (json['pickup_status'] ?? 'assigned').toString(),
      scheduledWindow: json['scheduled_window'] as String?,
      area: json['area'] as String?,
      city: json['city'] as String?,
      addressLine: json['address_line'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      hasCoordinates: (json['has_coordinates'] as bool?) ?? false,
      assignedRouteId: json['assigned_route_id'] as String?,
    );
  }
}

class CollectorRouteModel {
  final String id;
  final String collectorUserId;
  final String routeDate;
  final String title;
  final String status;
  final String optimizationMode;
  final double? originLatitude;
  final double? originLongitude;
  final double? estimatedDistanceKm;
  final String? distanceLabel;
  final int missingCoordinatesCount;
  final int completedStopsCount;
  final int pendingStopsCount;
  final List<RouteStopModel> stops;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;

  const CollectorRouteModel({
    required this.id,
    required this.collectorUserId,
    required this.routeDate,
    required this.title,
    required this.status,
    this.optimizationMode = 'manual',
    this.originLatitude,
    this.originLongitude,
    this.estimatedDistanceKm,
    this.distanceLabel,
    this.missingCoordinatesCount = 0,
    this.completedStopsCount = 0,
    this.pendingStopsCount = 0,
    this.stops = const [],
    this.createdAt,
    this.updatedAt,
    this.completedAt,
    this.cancelledAt,
  });

  bool get isEditable => status == 'planned' || status == 'active';

  factory CollectorRouteModel.fromJson(Map<String, dynamic> json) {
    final rawStops = json['stops'] as List<dynamic>? ?? const [];
    return CollectorRouteModel(
      id: (json['id'] ?? '').toString(),
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      routeDate: (json['route_date'] ?? '').toString(),
      title: (json['title'] ?? 'Daily Collection Route').toString(),
      status: (json['status'] ?? 'planned').toString(),
      optimizationMode: (json['optimization_mode'] ?? 'manual').toString(),
      originLatitude: (json['origin_latitude'] as num?)?.toDouble(),
      originLongitude: (json['origin_longitude'] as num?)?.toDouble(),
      estimatedDistanceKm: (json['estimated_distance_km'] as num?)?.toDouble(),
      distanceLabel: json['distance_label'] as String?,
      missingCoordinatesCount:
          (json['missing_coordinates_count'] as num?)?.toInt() ?? 0,
      completedStopsCount:
          (json['completed_stops_count'] as num?)?.toInt() ?? 0,
      pendingStopsCount: (json['pending_stops_count'] as num?)?.toInt() ?? 0,
      stops: rawStops
          .whereType<Map<String, dynamic>>()
          .map(RouteStopModel.fromJson)
          .toList(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
      cancelledAt: json['cancelled_at'] != null
          ? DateTime.tryParse(json['cancelled_at'].toString())
          : null,
    );
  }
}

class TripModel {
  final String id;
  final String collectorUserId;
  final String? routeId;
  final String status;
  final DateTime? startedAt;
  final DateTime? pausedAt;
  final DateTime? stoppedAt;
  final DateTime? completedAt;
  final double? lastLatitude;
  final double? lastLongitude;
  final double? lastAccuracyM;
  final DateTime? lastPingAt;
  final int pointsRetainedCount;

  const TripModel({
    required this.id,
    required this.collectorUserId,
    this.routeId,
    required this.status,
    this.startedAt,
    this.pausedAt,
    this.stoppedAt,
    this.completedAt,
    this.lastLatitude,
    this.lastLongitude,
    this.lastAccuracyM,
    this.lastPingAt,
    this.pointsRetainedCount = 0,
  });

  bool get isActive => status == 'active';
  bool get isPaused => status == 'paused';
  bool get isLiveOrPaused => isActive || isPaused;

  factory TripModel.fromJson(Map<String, dynamic> json) {
    return TripModel(
      id: (json['id'] ?? '').toString(),
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      routeId: json['route_id'] as String?,
      status: (json['status'] ?? 'active').toString(),
      startedAt: json['started_at'] != null
          ? DateTime.tryParse(json['started_at'].toString())
          : null,
      pausedAt: json['paused_at'] != null
          ? DateTime.tryParse(json['paused_at'].toString())
          : null,
      stoppedAt: json['stopped_at'] != null
          ? DateTime.tryParse(json['stopped_at'].toString())
          : null,
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
      lastLatitude: (json['last_latitude'] as num?)?.toDouble(),
      lastLongitude: (json['last_longitude'] as num?)?.toDouble(),
      lastAccuracyM: (json['last_accuracy_m'] as num?)?.toDouble(),
      lastPingAt: json['last_ping_at'] != null
          ? DateTime.tryParse(json['last_ping_at'].toString())
          : null,
      pointsRetainedCount:
          (json['points_retained_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class TripProgressModel {
  final String tripId;
  final String collectorUserId;
  final String status;
  final String? routeId;
  final String? routeStatus;
  final int totalStops;
  final int completedStops;
  final int skippedStops;
  final int pendingStops;
  final RouteStopModel? currentStop;
  final RouteStopModel? nextStop;
  final double? estimatedDistanceKm;
  final String? distanceLabel;
  final int pointsRetainedCount;
  final DateTime? lastPingAt;

  const TripProgressModel({
    required this.tripId,
    required this.collectorUserId,
    required this.status,
    this.routeId,
    this.routeStatus,
    this.totalStops = 0,
    this.completedStops = 0,
    this.skippedStops = 0,
    this.pendingStops = 0,
    this.currentStop,
    this.nextStop,
    this.estimatedDistanceKm,
    this.distanceLabel,
    this.pointsRetainedCount = 0,
    this.lastPingAt,
  });

  factory TripProgressModel.fromJson(Map<String, dynamic> json) {
    final cur = json['current_stop'];
    final nxt = json['next_stop'];
    return TripProgressModel(
      tripId: (json['trip_id'] ?? '').toString(),
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      routeId: json['route_id'] as String?,
      routeStatus: json['route_status'] as String?,
      totalStops: (json['total_stops'] as num?)?.toInt() ?? 0,
      completedStops: (json['completed_stops'] as num?)?.toInt() ?? 0,
      skippedStops: (json['skipped_stops'] as num?)?.toInt() ?? 0,
      pendingStops: (json['pending_stops'] as num?)?.toInt() ?? 0,
      currentStop: cur is Map<String, dynamic>
          ? RouteStopModel.fromJson(cur)
          : null,
      nextStop: nxt is Map<String, dynamic>
          ? RouteStopModel.fromJson(nxt)
          : null,
      estimatedDistanceKm: (json['estimated_distance_km'] as num?)?.toDouble(),
      distanceLabel: json['distance_label'] as String?,
      pointsRetainedCount:
          (json['points_retained_count'] as num?)?.toInt() ?? 0,
      lastPingAt: json['last_ping_at'] != null
          ? DateTime.tryParse(json['last_ping_at'].toString())
          : null,
    );
  }
}

class CurrentTripResponseModel {
  final bool hasActiveTrip;
  final TripModel? trip;
  final CollectorRouteModel? route;
  final TripProgressModel? progress;

  const CurrentTripResponseModel({
    this.hasActiveTrip = false,
    this.trip,
    this.route,
    this.progress,
  });

  factory CurrentTripResponseModel.fromJson(Map<String, dynamic> json) {
    final t = json['trip'];
    final r = json['route'];
    final p = json['progress'];
    return CurrentTripResponseModel(
      hasActiveTrip: (json['has_active_trip'] as bool?) ?? false,
      trip: t is Map<String, dynamic> ? TripModel.fromJson(t) : null,
      route: r is Map<String, dynamic> ? CollectorRouteModel.fromJson(r) : null,
      progress: p is Map<String, dynamic> ? TripProgressModel.fromJson(p) : null,
    );
  }
}

/// Privacy-preserving household pickup tracking response (approximate area only).
class HouseholdPickupTrackingModel {
  final String pickupId;
  final String pickupStatus;
  final String trackingStatus;
  final bool trackingActive;
  final double? approxLatitude;
  final double? approxLongitude;
  final double? approxDistanceKm;
  final String locationPrecision;
  final int? stopSequence;
  final DateTime? lastUpdatedAt;
  final String privacyNote;

  const HouseholdPickupTrackingModel({
    required this.pickupId,
    required this.pickupStatus,
    required this.trackingStatus,
    this.trackingActive = false,
    this.approxLatitude,
    this.approxLongitude,
    this.approxDistanceKm,
    this.locationPrecision = 'unavailable',
    this.stopSequence,
    this.lastUpdatedAt,
    this.privacyNote = '',
  });

  bool get hasApproxCoordinates =>
      approxLatitude != null && approxLongitude != null;

  KabadiMapMarkerData? toApproxMapMarkerData() {
    if (!hasApproxCoordinates) return null;
    return KabadiMapMarkerData(
      id: 'tracking_$pickupId',
      title: 'Collector Approx. Location',
      subtitle: 'Status: ${trackingStatus.replaceAll('_', ' ').toUpperCase()}',
      roleTag: 'listing',
      approxLatitude: approxLatitude,
      approxLongitude: approxLongitude,
      locationPrecision: 'approximate_area',
      distanceKm: approxDistanceKm,
    );
  }

  factory HouseholdPickupTrackingModel.fromJson(Map<String, dynamic> json) {
    return HouseholdPickupTrackingModel(
      pickupId: (json['pickup_id'] ?? '').toString(),
      pickupStatus: (json['pickup_status'] ?? '').toString(),
      trackingStatus: (json['tracking_status'] ?? 'not_started').toString(),
      trackingActive: (json['tracking_active'] as bool?) ?? false,
      approxLatitude: (json['approx_latitude'] as num?)?.toDouble(),
      approxLongitude: (json['approx_longitude'] as num?)?.toDouble(),
      approxDistanceKm: (json['approx_distance_km'] as num?)?.toDouble(),
      locationPrecision: (json['location_precision'] ?? 'unavailable').toString(),
      stopSequence: (json['stop_sequence'] as num?)?.toInt(),
      lastUpdatedAt: json['last_updated_at'] != null
          ? DateTime.tryParse(json['last_updated_at'].toString())
          : null,
      privacyNote: (json['privacy_note'] ?? '').toString(),
    );
  }
}

class AdminActiveTripSummaryModel {
  final String tripId;
  final String collectorUserId;
  final String collectorName;
  final String status;
  final String? routeId;
  final String? routeTitle;
  final int totalStops;
  final int completedStops;
  final int pendingStops;
  final DateTime? startedAt;
  final DateTime? lastPingAt;

  const AdminActiveTripSummaryModel({
    required this.tripId,
    required this.collectorUserId,
    required this.collectorName,
    required this.status,
    this.routeId,
    this.routeTitle,
    this.totalStops = 0,
    this.completedStops = 0,
    this.pendingStops = 0,
    this.startedAt,
    this.lastPingAt,
  });

  factory AdminActiveTripSummaryModel.fromJson(Map<String, dynamic> json) {
    return AdminActiveTripSummaryModel(
      tripId: (json['trip_id'] ?? '').toString(),
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      collectorName: (json['collector_name'] ?? 'Collector').toString(),
      status: (json['status'] ?? 'active').toString(),
      routeId: json['route_id'] as String?,
      routeTitle: json['route_title'] as String?,
      totalStops: (json['total_stops'] as num?)?.toInt() ?? 0,
      completedStops: (json['completed_stops'] as num?)?.toInt() ?? 0,
      pendingStops: (json['pending_stops'] as num?)?.toInt() ?? 0,
      startedAt: json['started_at'] != null
          ? DateTime.tryParse(json['started_at'].toString())
          : null,
      lastPingAt: json['last_ping_at'] != null
          ? DateTime.tryParse(json['last_ping_at'].toString())
          : null,
    );
  }
}

class AdminTripsOverviewModel {
  final int activeTripCount;
  final int pausedTripCount;
  final int totalActiveOrPaused;
  final List<AdminActiveTripSummaryModel> trips;

  const AdminTripsOverviewModel({
    this.activeTripCount = 0,
    this.pausedTripCount = 0,
    this.totalActiveOrPaused = 0,
    this.trips = const [],
  });

  factory AdminTripsOverviewModel.fromJson(Map<String, dynamic> json) {
    final raw = json['trips'] as List<dynamic>? ?? const [];
    return AdminTripsOverviewModel(
      activeTripCount: (json['active_trip_count'] as num?)?.toInt() ?? 0,
      pausedTripCount: (json['paused_trip_count'] as num?)?.toInt() ?? 0,
      totalActiveOrPaused:
          (json['total_active_or_paused'] as num?)?.toInt() ?? 0,
      trips: raw
          .whereType<Map<String, dynamic>>()
          .map(AdminActiveTripSummaryModel.fromJson)
          .toList(),
    );
  }
}
