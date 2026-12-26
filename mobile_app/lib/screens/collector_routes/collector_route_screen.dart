import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/location_model.dart';
import '../../models/route_trip_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/device_location_service.dart';
import '../../services/route_trip_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/maps/kabadi_map_view.dart';
import '../../widgets/responsive_layout.dart';

/// Collector Route Optimization & Foreground Active-Trip Tracking Workspace.
///
/// Strictly enforces foreground-only GPS tracking while a trip is explicitly active
/// and never runs 24/7 background location tracking.
class CollectorRouteScreen extends StatefulWidget {
  final RouteTripService? routeTripService;
  final DeviceLocationProvider? deviceLocationProvider;
  final bool enableForegroundTimer;

  const CollectorRouteScreen({
    super.key,
    this.routeTripService,
    this.deviceLocationProvider,
    this.enableForegroundTimer = true,
  });

  @override
  State<CollectorRouteScreen> createState() => _CollectorRouteScreenState();
}

class _CollectorRouteScreenState extends State<CollectorRouteScreen>
    with WidgetsBindingObserver {
  RouteTripService get _service =>
      widget.routeTripService ?? RouteTripService.instance;
  DeviceLocationProvider get _deviceLocation =>
      widget.deviceLocationProvider ?? const GeolocatorDeviceLocationProvider();

  bool _isLoading = false;
  String? _error;
  bool _busyAction = false;

  List<EligiblePickupModel> _eligiblePickups = const [];
  List<CollectorRouteModel> _routes = const [];
  CollectorRouteModel? _selectedRoute;
  CurrentTripResponseModel _currentTrip = const CurrentTripResponseModel();

  String _gpsPermissionSummary =
      'Foreground GPS idle (requested only while Active Trip is running).';
  DateTime? _lastForegroundPingAt;
  Timer? _foregroundPingTimer;
  bool _isAppForeground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (AuthService.instance.currentUser?.role == UserRole.kabadiwala) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _stopForegroundTimer();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    _isAppForeground = isResumed;
    if (!isResumed) {
      // Strictly foreground-only: pause timer when app leaves foreground
      _stopForegroundTimer();
    } else if (_currentTrip.trip?.isActive == true &&
        widget.enableForegroundTimer) {
      _startForegroundTimer();
    }
  }

  void _startForegroundTimer() {
    if (!widget.enableForegroundTimer || _foregroundPingTimer != null) return;
    _foregroundPingTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) {
        if (mounted &&
            _isAppForeground &&
            _currentTrip.trip?.isActive == true) {
          _sendForegroundGpsPing(silentOnError: true);
        } else {
          _stopForegroundTimer();
        }
      },
    );
  }

  void _stopForegroundTimer() {
    _foregroundPingTimer?.cancel();
    _foregroundPingTimer = null;
  }

  void _syncTimerWithTrip() {
    if (_currentTrip.trip?.isActive == true &&
        _isAppForeground &&
        widget.enableForegroundTimer) {
      _startForegroundTimer();
    } else {
      _stopForegroundTimer();
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchEligiblePickups(),
        _service.fetchRoutes(),
        _service.fetchCurrentTrip(),
      ]);
      if (!mounted) return;
      final eligible = results[0] as List<EligiblePickupModel>;
      final routes = results[1] as List<CollectorRouteModel>;
      final tripResp = results[2] as CurrentTripResponseModel;

      CollectorRouteModel? picked = _selectedRoute != null
          ? routes.cast<CollectorRouteModel?>().firstWhere(
                (r) => r?.id == _selectedRoute!.id,
                orElse: () => null,
              )
          : null;
      picked ??= tripResp.route ?? (routes.isNotEmpty ? routes.first : null);

      setState(() {
        _eligiblePickups = eligible;
        _routes = routes;
        _currentTrip = tripResp;
        _selectedRoute = picked;
        _isLoading = false;
      });
      _syncTimerWithTrip();
    } on RouteTripApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _sendForegroundGpsPing({bool silentOnError = false}) async {
    final trip = _currentTrip.trip;
    if (trip == null || !trip.isActive) return;

    final locResult = await _deviceLocation.fetchCurrentPosition();
    if (!mounted) return;

    switch (locResult.status) {
      case DeviceLocationStatus.denied:
        setState(() {
          _gpsPermissionSummary =
              'GPS permission denied — foreground tracking paused on device.';
        });
        return;
      case DeviceLocationStatus.permanentlyDenied:
        setState(() {
          _gpsPermissionSummary =
              'GPS permanently denied in settings. Enable location permission to send live updates.';
        });
        return;
      case DeviceLocationStatus.serviceDisabled:
        setState(() {
          _gpsPermissionSummary =
              'Device GPS / Location Services disabled.';
        });
        return;
      case DeviceLocationStatus.unavailable:
        setState(() {
          _gpsPermissionSummary =
              locResult.message ?? 'Device GPS unavailable right now.';
        });
        return;
      case DeviceLocationStatus.granted:
        break;
    }

    try {
      final updatedTrip = await _service.sendGpsPing(
        tripId: trip.id,
        latitude: locResult.latitude!,
        longitude: locResult.longitude!,
      );
      if (!mounted) return;
      setState(() {
        _lastForegroundPingAt = DateTime.now();
        _gpsPermissionSummary =
            'Foreground GPS Active (${locResult.latitude!.toStringAsFixed(4)}, ${locResult.longitude!.toStringAsFixed(4)})';
        _currentTrip = CurrentTripResponseModel(
          hasActiveTrip: updatedTrip.isLiveOrPaused,
          trip: updatedTrip,
          route: _currentTrip.route,
          progress: _currentTrip.progress,
        );
      });
    } on RouteTripApiException catch (e) {
      if (!mounted || silentOnError) return;
      _showSnack(e.message, isError: true);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.primary,
      ),
    );
  }

  Future<void> _openCreateRouteDialog() async {
    final available = _eligiblePickups
        .where((p) => p.assignedRouteId == null)
        .toList();
    if (available.isEmpty) {
      _showSnack(
        'All assigned pickups are already planned or no open assigned pickups are available.',
      );
      return;
    }

    final titleCtrl = TextEditingController(text: 'Daily Collection Route');
    final selectedIds = available.map((e) => e.pickupId).toSet();
    bool optimizeNow = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Create Daily Route',
          maxWidth: 540,
          disposeOnUnmount: [titleCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Route Title'),
              ),
              const SizedBox(height: 10),
              Text(
                'Select Assigned Pickups (${selectedIds.length}/${available.length})',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppTypography.of(ctx).body,
                ),
              ),
              const SizedBox(height: 6),
              for (final p in available)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: selectedIds.contains(p.pickupId),
                  title: Text(p.listingTitle ?? 'Pickup ${p.pickupId.substring(0, 6)}'),
                  subtitle: Text(
                    '${p.area ?? p.city ?? 'Area unset'} • ${p.hasCoordinates ? 'Coordinates ready' : 'Missing coordinates'}',
                  ),
                  onChanged: (v) {
                    setDlg(() {
                      if (v == true) {
                        selectedIds.add(p.pickupId);
                      } else {
                        selectedIds.remove(p.pickupId);
                      }
                    });
                  },
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Optimize Stop Order (Haversine)'),
                value: optimizeNow,
                onChanged: (v) => setDlg(() => optimizeNow = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: selectedIds.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: const Text('Create Route'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    await _runRouteOp(
      () => _service.createRoute(
        title: titleCtrl.text.trim(),
        pickupIds: selectedIds.toList(),
        optimizeImmediately: optimizeNow,
      ),
      successMessage: 'Daily route created.',
    );
  }

  Future<void> _runRouteOp(
    Future<CollectorRouteModel> Function() op, {
    String? successMessage,
  }) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      final updated = await op();
      await _loadAll();
      if (mounted) {
        setState(() => _selectedRoute = updated);
        if (successMessage != null) _showSnack(successMessage);
      }
    } on RouteTripApiException catch (e) {
      _showSnack(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _moveStop(CollectorRouteModel route, int index, int delta) async {
    final stops = [...route.stops];
    final targetIdx = index + delta;
    if (targetIdx < 0 || targetIdx >= stops.length) return;
    if (stops[index].isLocked || stops[targetIdx].isLocked) {
      _showSnack(
        'Completed, arrived, or skipped stops are locked in sequence.',
        isError: true,
      );
      return;
    }
    final moved = stops.removeAt(index);
    stops.insert(targetIdx, moved);
    await _runRouteOp(
      () => _service.reorderStops(
        route.id,
        stops.map((s) => s.id).toList(),
      ),
      successMessage: 'Stop sequence updated.',
    );
  }

  Future<void> _startTripForRoute(CollectorRouteModel route) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      final started = await _service.startTrip(routeId: route.id);
      if (!mounted) return;
      setState(() {
        _currentTrip = started;
        if (started.route != null) _selectedRoute = started.route;
      });
      _syncTimerWithTrip();
      await _sendForegroundGpsPing(silentOnError: true);
      await _loadAll();
      _showSnack('Foreground Active Trip started.');
    } on RouteTripApiException catch (e) {
      _showSnack(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _transitionCurrentTrip(String action) async {
    final trip = _currentTrip.trip;
    if (trip == null || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      if (action == 'pause') {
        await _service.pauseTrip(trip.id);
      } else if (action == 'resume') {
        await _service.resumeTrip(trip.id);
      } else if (action == 'stop') {
        await _service.stopTrip(trip.id);
      } else if (action == 'complete') {
        await _service.completeTrip(trip.id);
      }
      await _loadAll();
      if (action == 'resume') {
        await _sendForegroundGpsPing(silentOnError: true);
      }
      _showSnack('Trip status updated ($action).');
    } on RouteTripApiException catch (e) {
      _showSnack(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Widget _buildActiveTripPanel(BuildContext context) {
    final typo = AppTypography.of(context);
    final trip = _currentTrip.trip;
    final progress = _currentTrip.progress;

    if (trip == null) {
      return AppCard(
        backgroundColor: AppColors.surfaceVariant,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.gps_off_rounded, color: AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Active Trip GPS: Idle',
                    style: TextStyle(
                      fontSize: typo.cardHeading,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Foreground GPS stays off until you explicitly start an active trip.',
                    style: TextStyle(
                      fontSize: typo.secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (_selectedRoute != null && _selectedRoute!.isEditable)
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: _busyAction
                    ? null
                    : () => _startTripForRoute(_selectedRoute!),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Start Trip'),
              ),
          ],
        ),
      );
    }

    final isActive = trip.isActive;
    final bannerColor = isActive
        ? AppColors.successContainer
        : AppColors.warningContainer;
    final currentStop = progress?.currentStop;
    final nextStop = progress?.nextStop;

    return AppCard(
      backgroundColor: bannerColor.withValues(alpha: 0.72),
      borderSide: BorderSide(
        color: isActive ? AppColors.primary : AppColors.warning,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isActive
                        ? Icons.my_location_rounded
                        : Icons.pause_circle_outline_rounded,
                    color: isActive ? AppColors.primaryDark : AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isActive
                        ? 'Foreground Tracking Active'
                        : 'Trip Tracking Paused',
                    style: TextStyle(
                      fontSize: typo.cardHeading,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              Chip(
                label: Text(
                  progress != null
                      ? '${progress.completedStops}/${progress.totalStops} stops done'
                      : '${trip.pointsRetainedCount} pings',
                ),
                backgroundColor: Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _gpsPermissionSummary,
            style: TextStyle(
              fontSize: typo.secondary,
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (_lastForegroundPingAt != null || trip.lastPingAt != null)
            Text(
              'Last foreground ping: ${(_lastForegroundPingAt ?? trip.lastPingAt)!.toLocal().toIso8601String().substring(11, 19)}',
              style: TextStyle(
                fontSize: typo.statusChip,
                color: AppColors.textSecondary,
              ),
            ),
          if (currentStop != null || nextStop != null) ...[
            const SizedBox(height: 8),
            if (currentStop != null)
              Text(
                'Current stop: #${currentStop.sequenceOrder} ${currentStop.listingTitle ?? currentStop.pickupId}',
                style: TextStyle(
                  fontSize: typo.body,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (nextStop != null)
              Text(
                'Next stop: #${nextStop.sequenceOrder} ${nextStop.listingTitle ?? nextStop.pickupId}',
                style: TextStyle(
                  fontSize: typo.secondary,
                  color: AppColors.textSecondary,
                ),
              ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (isActive) ...[
                OutlinedButton.icon(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: _busyAction
                      ? null
                      : () => _sendForegroundGpsPing(silentOnError: false),
                  icon: const Icon(Icons.gps_fixed_rounded, size: 17),
                  label: const Text('Send GPS Ping'),
                ),
                OutlinedButton.icon(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed:
                      _busyAction ? null : () => _transitionCurrentTrip('pause'),
                  icon: const Icon(Icons.pause_rounded, size: 17),
                  label: const Text('Pause'),
                ),
              ] else
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed:
                      _busyAction ? null : () => _transitionCurrentTrip('resume'),
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text('Resume Tracking'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                ),
                onPressed:
                    _busyAction ? null : () => _transitionCurrentTrip('stop'),
                icon: const Icon(Icons.stop_circle_outlined, size: 17),
                label: const Text('Stop Tracking'),
              ),
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: _busyAction
                    ? null
                    : () => _transitionCurrentTrip('complete'),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                label: const Text('Complete Trip'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStopCard(
    BuildContext context,
    CollectorRouteModel route,
    RouteStopModel stop,
    int index,
  ) {
    final typo = AppTypography.of(context);
    final areaCity = [
      stop.addressLine,
      stop.area,
      stop.city,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');

    final Color badgeColor = switch (stop.status) {
      'completed' => AppColors.successContainer,
      'arrived' => AppColors.secondaryLight,
      'skipped' => AppColors.warningContainer,
      _ => AppColors.surfaceVariant,
    };

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: AppColors.primary,
                child: Text(
                  '${stop.sequenceOrder}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  stop.listingTitle ?? 'Pickup Stop',
                  style: TextStyle(
                    fontSize: typo.cardHeading,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Chip(
                label: Text(stop.status.toUpperCase()),
                backgroundColor: badgeColor,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              if (stop.listingCategory != null)
                Text(
                  '${stop.listingCategory}${stop.estimatedWeightKg != null ? ' • ${stop.estimatedWeightKg!.toStringAsFixed(1)} kg' : ''}',
                  style: TextStyle(fontSize: typo.secondary),
                ),
              Text(
                'Pickup: ${stop.pickupStatus}',
                style: TextStyle(
                  fontSize: typo.secondary,
                  color: AppColors.textSecondary,
                ),
              ),
              if (stop.distanceFromPrevKm != null)
                Text(
                  '${stop.distanceFromPrevKm!.toStringAsFixed(1)} km leg',
                  style: TextStyle(
                    fontSize: typo.statusChip,
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          if (areaCity.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              areaCity,
              style: TextStyle(
                fontSize: typo.secondary,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (!stop.hasCoordinates) ...[
            const SizedBox(height: 4),
            Text(
              'Missing pickup coordinates — sequence uses manual fallback.',
              style: TextStyle(
                fontSize: typo.statusChip,
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (route.isEditable && !stop.isTerminal) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (!stop.isLocked && index > 0)
                  OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: _busyAction
                        ? null
                        : () => _moveStop(route, index, -1),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                    label: const Text('Move Up'),
                  ),
                if (!stop.isLocked && index < route.stops.length - 1)
                  OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: _busyAction
                        ? null
                        : () => _moveStop(route, index, 1),
                    icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                    label: const Text('Move Down'),
                  ),
                if (stop.status == 'pending')
                  OutlinedButton(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: _busyAction
                        ? null
                        : () => _runRouteOp(
                            () => _service.arriveAtStop(route.id, stop.id),
                            successMessage: 'Arrival recorded.',
                          ),
                    child: const Text('Mark Arrived'),
                  ),
                ElevatedButton(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: _busyAction
                      ? null
                      : () => _runRouteOp(
                          () => _service.completeStop(route.id, stop.id),
                          successMessage: 'Stop marked completed.',
                        ),
                  child: const Text('Complete Stop'),
                ),
                TextButton(
                  onPressed: _busyAction
                      ? null
                      : () => _runRouteOp(
                          () => _service.skipStop(route.id, stop.id),
                          successMessage: 'Stop skipped.',
                        ),
                  child: const Text('Skip'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    if (user == null || user.role != UserRole.kabadiwala) {
      return Theme(
        data: AppTheme.themeForContext(context),
        child: Scaffold(
          appBar: AppBar(title: const Text('Collector Route Planner')),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Route Planning and Active Trip GPS are available only to Collector accounts.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
    }

    final typo = AppTypography.of(context);
    final selectedRoute = _selectedRoute;
    final mapMarkers = <KabadiMapMarkerData>[
      if (selectedRoute != null)
        ...selectedRoute.stops.map((s) => s.toMapMarkerData()),
      if (_currentTrip.trip?.lastLatitude != null &&
          _currentTrip.trip?.lastLongitude != null)
        KabadiMapMarkerData(
          id: 'collector_live',
          title: 'Your Active Trip Position',
          subtitle: 'Foreground GPS',
          roleTag: 'picker',
          latitude: _currentTrip.trip!.lastLatitude,
          longitude: _currentTrip.trip!.lastLongitude,
          locationPrecision: 'exact',
        ),
    ];

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Route Planner & Active Trip'),
          actions: [
            IconButton(
              tooltip: 'Create Daily Route',
              onPressed: _busyAction ? null : _openCreateRouteDialog,
              icon: const Icon(Icons.add_road_rounded),
            ),
            IconButton(
              tooltip: 'Refresh Routes',
              onPressed: _isLoading ? null : _loadAll,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: _isLoading && _routes.isEmpty && _eligiblePickups.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _routes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, style: const TextStyle(color: AppColors.error)),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _loadAll,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadAll,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      AppConstants.spacingMd,
                      0,
                      AppConstants.floatingOverlayBottomClearance,
                    ),
                    children: [
                      ResponsivePageContainer(
                        desktopMaxWidth: AppConstants.desktopMaxWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FadeSlideEntrance(
                              child: _buildActiveTripPanel(context),
                            ),
                            const SizedBox(height: 14),
                            if (_routes.isEmpty)
                              AppCard(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _eligiblePickups.isEmpty
                                          ? 'No Assigned Pickups Ready'
                                          : 'No Active Collection Route Yet',
                                      style: TextStyle(
                                        fontSize: typo.sectionHeading,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _eligiblePickups.isEmpty
                                          ? 'Accept household pickup requests first to plan and optimize a daily route.'
                                          : 'You have ${_eligiblePickups.length} assigned pickup(s) ready to sequence.',
                                      style: TextStyle(
                                        fontSize: typo.secondary,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    ElevatedButton.icon(
                                      style: AdaptiveButtonStyles.inlinePrimary,
                                      onPressed: _eligiblePickups.isEmpty
                                          ? null
                                          : _openCreateRouteDialog,
                                      icon: const Icon(Icons.add_road_rounded),
                                      label: const Text('Create Daily Route'),
                                    ),
                                  ],
                                ),
                              )
                            else if (selectedRoute != null) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      initialValue: selectedRoute.id,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Active / Saved Daily Routes',
                                      ),
                                      items: _routes
                                          .map(
                                            (r) => DropdownMenuItem(
                                              value: r.id,
                                              child: Text(
                                                '${r.title} (${r.status.toUpperCase()})',
                                              ),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (id) {
                                        if (id == null) return;
                                        setState(() {
                                          _selectedRoute = _routes.firstWhere(
                                            (r) => r.id == id,
                                          );
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  OutlinedButton.icon(
                                    style: AdaptiveButtonStyles.inlineOutlined,
                                    onPressed: _openCreateRouteDialog,
                                    icon: const Icon(Icons.add_rounded, size: 18),
                                    label: const Text('New Route'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              AppCard(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Chip(
                                          label: Text(
                                            selectedRoute.status.toUpperCase(),
                                          ),
                                          backgroundColor:
                                              selectedRoute.status == 'completed'
                                              ? AppColors.successContainer
                                              : AppColors.secondaryLight,
                                        ),
                                        if (selectedRoute.estimatedDistanceKm !=
                                            null)
                                          Text(
                                            '${selectedRoute.estimatedDistanceKm!.toStringAsFixed(1)} km total',
                                            style: TextStyle(
                                              fontSize: typo.cardHeading,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.primaryDark,
                                            ),
                                          ),
                                        Text(
                                          selectedRoute.distanceLabel ??
                                              'Estimated straight-line distance',
                                          style: TextStyle(
                                            fontSize: typo.secondary,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (selectedRoute.isEditable) ...[
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          ElevatedButton.icon(
                                            style: AdaptiveButtonStyles
                                                .inlinePrimary,
                                            onPressed: _busyAction
                                                ? null
                                                : () => _runRouteOp(
                                                    () => _service.optimizeRoute(
                                                      selectedRoute.id,
                                                    ),
                                                    successMessage:
                                                        'Route sequence optimized.',
                                                  ),
                                            icon: const Icon(
                                              Icons.auto_fix_high_rounded,
                                              size: 17,
                                            ),
                                            label: const Text('Optimize Route'),
                                          ),
                                          OutlinedButton.icon(
                                            style: AdaptiveButtonStyles
                                                .inlineOutlined,
                                            onPressed: _busyAction
                                                ? null
                                                : () => _runRouteOp(
                                                    () => _service
                                                        .recalculateRoute(
                                                          selectedRoute.id,
                                                        ),
                                                    successMessage:
                                                        'Distances recalculated.',
                                                  ),
                                            icon: const Icon(
                                              Icons.calculate_outlined,
                                              size: 17,
                                            ),
                                            label: const Text('Recalculate'),
                                          ),
                                          if (_currentTrip.trip == null)
                                            ElevatedButton.icon(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed: _busyAction
                                                  ? null
                                                  : () => _startTripForRoute(
                                                      selectedRoute,
                                                    ),
                                              icon: const Icon(
                                                Icons.play_arrow_rounded,
                                                size: 17,
                                              ),
                                              label: const Text('Start Trip'),
                                            ),
                                          OutlinedButton(
                                            style: AdaptiveButtonStyles
                                                .inlineOutlined,
                                            onPressed: _busyAction
                                                ? null
                                                : () => _runRouteOp(
                                                    () => _service.completeRoute(
                                                      selectedRoute.id,
                                                    ),
                                                    successMessage:
                                                        'Route completed.',
                                                  ),
                                            child: const Text('Complete Route'),
                                          ),
                                        ],
                                      ),
                                    ] else
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          'This route is ${selectedRoute.status} and locked from edits.',
                                          style: TextStyle(
                                            fontSize: typo.secondary,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              ResponsiveSplitView(
                                primaryFlex: 5,
                                secondaryFlex: 6,
                                splitMinWidth: 940,
                                gap: 18,
                                primary: KabadiMapView(
                                  height: ScreenSize.of(context) ==
                                          ScreenSize.desktop
                                      ? 380
                                      : 250,
                                  markers: mapMarkers,
                                  emptyMessage:
                                      'Stops on this route do not have map coordinates yet.',
                                ),
                                secondary: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Ordered Stops (${selectedRoute.stops.length})',
                                      style: TextStyle(
                                        fontSize: typo.sectionHeading,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    for (var i = 0;
                                        i < selectedRoute.stops.length;
                                        i++) ...[
                                      _buildStopCard(
                                        context,
                                        selectedRoute,
                                        selectedRoute.stops[i],
                                        i,
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
