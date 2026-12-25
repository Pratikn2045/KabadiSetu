import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../models/location_model.dart';
import 'map_loading_state.dart';
import 'map_location_marker.dart';

/// Privacy-enforcing interactive map widget built on flutter_map + latlong2.
///
/// Renders exact markers only when authorized exact coordinates are present,
/// renders an area circle + approximate marker when only coarse coordinates
/// exist, and never reverse-engineers or fabricates missing coordinates.
class KabadiMapView extends StatefulWidget {
  final List<KabadiMapMarkerData> markers;
  final String? selectedMarkerId;
  final ValueChanged<KabadiMapMarkerData>? onMarkerTap;
  final ValueChanged<LatLng>? onMapTap;
  final double? initialLatitude;
  final double? initialLongitude;
  final double height;
  final bool interactive;
  final bool enableTileLayer;
  final TileProvider? tileProvider;
  final String? emptyMessage;

  const KabadiMapView({
    super.key,
    required this.markers,
    this.selectedMarkerId,
    this.onMarkerTap,
    this.onMapTap,
    this.initialLatitude,
    this.initialLongitude,
    this.height = 280,
    this.interactive = true,
    this.enableTileLayer = true,
    this.tileProvider,
    this.emptyMessage,
  });

  @override
  State<KabadiMapView> createState() => _KabadiMapViewState();
}

class _KabadiMapViewState extends State<KabadiMapView> {
  final MapController _mapController = MapController();
  bool _tileLoadFailed = false;
  KabadiMapMarkerData? _internalSelected;

  static final LatLng _defaultFallbackCenter = const LatLng(18.5204, 73.8567);

  bool get _runningInWidgetTest {
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    return bindingName.contains('TestWidgetsFlutterBinding');
  }

  List<KabadiMapMarkerData> get _renderableMarkers =>
      widget.markers.where((m) => m.hasRenderableCoordinates).toList();

  KabadiMapMarkerData? get _activeSelection {
    final renderable = _renderableMarkers;
    if (widget.selectedMarkerId != null) {
      for (final m in renderable) {
        if (m.id == widget.selectedMarkerId) return m;
      }
    }
    if (_internalSelected != null) {
      for (final m in renderable) {
        if (m.id == _internalSelected!.id) return m;
      }
    }
    return renderable.length == 1 ? renderable.first : null;
  }

  MapOptions _buildOptions() {
    final points = _renderableMarkers
        .map((m) => LatLng(m.displayLatitude!, m.displayLongitude!))
        .toList();

    final LatLng center;
    final double zoom;
    if (widget.initialLatitude != null && widget.initialLongitude != null) {
      center = LatLng(widget.initialLatitude!, widget.initialLongitude!);
      zoom = 14.5;
    } else if (points.length == 1) {
      center = points.first;
      zoom = 14.0;
    } else if (points.length > 1) {
      center = points.first;
      zoom = 12.0;
    } else {
      center = _defaultFallbackCenter;
      zoom = 11.0;
    }

    final CameraFit? initialCameraFit = points.length >= 2 &&
            widget.initialLatitude == null &&
            widget.initialLongitude == null
        ? CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(points),
            padding: const EdgeInsets.all(48),
            maxZoom: 15.0,
          )
        : null;

    return MapOptions(
      initialCenter: center,
      initialZoom: zoom,
      initialCameraFit: initialCameraFit,
      minZoom: 3,
      maxZoom: 18,
      interactionOptions: InteractionOptions(
        flags: widget.interactive
            ? InteractiveFlag.all
            : InteractiveFlag.none,
      ),
      onTap: widget.onMapTap == null
          ? null
          : (_, latLng) => widget.onMapTap!(latLng),
    );
  }

  @override
  void didUpdateWidget(covariant KabadiMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialLatitude != null &&
        widget.initialLongitude != null &&
        (widget.initialLatitude != oldWidget.initialLatitude ||
            widget.initialLongitude != oldWidget.initialLongitude)) {
      try {
        _mapController.move(
          LatLng(widget.initialLatitude!, widget.initialLongitude!),
          14.5,
        );
      } catch (_) {
        // Ignore if map controller is not yet attached.
      }
    }
  }

  void _fitAllMarkers() {
    final pts = _renderableMarkers
        .map((m) => LatLng(m.displayLatitude!, m.displayLongitude!))
        .toList();
    if (pts.isEmpty) return;
    try {
      if (pts.length == 1) {
        _mapController.move(pts.first, 14.0);
      } else {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(pts),
            padding: const EdgeInsets.all(48),
            maxZoom: 15.0,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final renderable = _renderableMarkers;
    final selected = _activeSelection;
    final showNetworkTiles =
        widget.enableTileLayer &&
        (widget.tileProvider != null || !_runningInWidgetTest);
    final typography = AppTypography.of(context);

    final approxCircles = renderable
        .where((m) => m.isApproximate)
        .map(
          (m) => CircleMarker(
            point: LatLng(m.displayLatitude!, m.displayLongitude!),
            radius: 750,
            useRadiusInMeter: true,
            color: AppColors.warning.withValues(alpha: 0.14),
            borderColor: AppColors.warning.withValues(alpha: 0.65),
            borderStrokeWidth: 1.5,
          ),
        )
        .toList();

    final mapMarkers = renderable
        .map(
          (m) => Marker(
            point: LatLng(m.displayLatitude!, m.displayLongitude!),
            width: 40,
            height: 40,
            child: MapLocationMarker(
              data: m,
              selected: selected?.id == m.id,
              onTap: () {
                setState(() => _internalSelected = m);
                widget.onMarkerTap?.call(m);
              },
            ),
          ),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: widget.height.clamp(200.0, 620.0),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFFEAF2EC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: _buildOptions(),
                children: [
                  if (showNetworkTiles)
                    TileLayer(
                      urlTemplate: AppConstants.mapTileUrlTemplate,
                      userAgentPackageName:
                          AppConstants.mapUserAgentPackageName,
                      tileProvider: widget.tileProvider,
                      evictErrorTileStrategy:
                          EvictErrorTileStrategy.notVisible,
                      errorTileCallback: (_, _, _) {
                        if (!_tileLoadFailed && mounted) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() => _tileLoadFailed = true);
                          });
                        }
                      },
                    ),
                  if (approxCircles.isNotEmpty)
                    CircleLayer(circles: approxCircles),
                  if (mapMarkers.isNotEmpty) MarkerLayer(markers: mapMarkers),
                ],
              ),
              if (renderable.isEmpty && widget.onMapTap == null)
                Center(
                  child: Container(
                    margin: const EdgeInsets.all(20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.borderLight),
                    ),
                    child: Text(
                      widget.emptyMessage ??
                          'No saved map coordinates available for current items yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: typography.secondary,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              if (renderable.isNotEmpty)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(8),
                    child: IconButton(
                      tooltip: 'Fit all markers',
                      icon: const Icon(Icons.center_focus_strong_rounded, size: 18),
                      onPressed: _fitAllMarkers,
                    ),
                  ),
                ),
              Positioned(
                bottom: 6,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    showNetworkTiles
                        ? AppConstants.mapTileAttribution
                        : 'KabadiMap Preview Canvas',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_tileLoadFailed) ...[
          const SizedBox(height: 8),
          const MapTileErrorBanner(),
        ],
        if (selected != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        selected.title,
                        style: TextStyle(
                          fontSize: typography.cardHeading,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: selected.isApproximate
                            ? AppColors.warningContainer
                            : AppColors.successContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        selected.precisionLabel,
                        style: TextStyle(
                          fontSize: typography.statusChip,
                          fontWeight: FontWeight.w700,
                          color: selected.isApproximate
                              ? const Color(0xFF92400E)
                              : AppColors.primaryDark,
                        ),
                      ),
                    ),
                  ],
                ),
                if (selected.subtitle != null &&
                    selected.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    selected.subtitle!,
                    style: TextStyle(
                      fontSize: typography.secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (selected.hasExactCoordinates)
                      Text(
                        '${selected.latitude!.toStringAsFixed(5)}, ${selected.longitude!.toStringAsFixed(5)}',
                        style: TextStyle(
                          fontSize: typography.statusChip,
                          color: AppColors.textSecondary,
                        ),
                      )
                    else if (selected.hasApproxCoordinates)
                      Text(
                        'Area center ~${selected.approxLatitude!.toStringAsFixed(3)}, ${selected.approxLongitude!.toStringAsFixed(3)}',
                        style: TextStyle(
                          fontSize: typography.statusChip,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    if (selected.distanceKm != null)
                      Text(
                        '${selected.distanceKm!.toStringAsFixed(1)} km away',
                        style: TextStyle(
                          fontSize: typography.statusChip,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
