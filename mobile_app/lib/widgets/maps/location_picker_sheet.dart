import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../models/location_model.dart';
import '../../services/device_location_service.dart';
import '../../services/location_service.dart';
import '../responsive_layout.dart';
import 'kabadi_map_view.dart';
import 'map_loading_state.dart';

/// Selected coordinate + address result returned from [LocationPickerSheet].
class LocationSelectionResult {
  final String? savedLocationId;
  final String label;
  final String? addressLine;
  final String? area;
  final String? city;
  final double latitude;
  final double longitude;
  final bool isDefault;

  const LocationSelectionResult({
    this.savedLocationId,
    required this.label,
    this.addressLine,
    this.area,
    this.city,
    required this.latitude,
    required this.longitude,
    this.isDefault = false,
  });

  factory LocationSelectionResult.fromSaved(SavedLocationModel s) {
    return LocationSelectionResult(
      savedLocationId: s.id,
      label: s.label,
      addressLine: s.addressLine,
      area: s.area,
      city: s.city,
      latitude: s.latitude,
      longitude: s.longitude,
      isDefault: s.isDefault,
    );
  }
}

/// Reusable, responsive LocationPicker with map selection, foreground GPS lookup,
/// manual coordinate entry, and SavedLocation CRUD via /api/v1/locations.
class LocationPickerSheet extends StatefulWidget {
  final LocationService? locationService;
  final DeviceLocationProvider? deviceLocationProvider;
  final double? initialLatitude;
  final double? initialLongitude;
  final String? initialLabel;
  final String? initialAddressLine;
  final String? initialArea;
  final String? initialCity;
  final String title;
  final ValueChanged<LocationSelectionResult>? onSelected;
  final bool manageSavedLocationsOnly;

  const LocationPickerSheet({
    super.key,
    this.locationService,
    this.deviceLocationProvider,
    this.initialLatitude,
    this.initialLongitude,
    this.initialLabel,
    this.initialAddressLine,
    this.initialArea,
    this.initialCity,
    this.title = 'Select & Manage Location',
    this.onSelected,
    this.manageSavedLocationsOnly = false,
  });

  static Future<LocationSelectionResult?> show(
    BuildContext context, {
    LocationService? locationService,
    DeviceLocationProvider? deviceLocationProvider,
    double? initialLatitude,
    double? initialLongitude,
    String? initialLabel,
    String? initialAddressLine,
    String? initialArea,
    String? initialCity,
    String title = 'Select & Manage Location',
    bool manageSavedLocationsOnly = false,
  }) {
    final screen = ScreenSize.of(context);
    if (screen == ScreenSize.mobile) {
      return showModalBottomSheet<LocationSelectionResult>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.92,
            child: LocationPickerSheet(
              locationService: locationService,
              deviceLocationProvider: deviceLocationProvider,
              initialLatitude: initialLatitude,
              initialLongitude: initialLongitude,
              initialLabel: initialLabel,
              initialAddressLine: initialAddressLine,
              initialArea: initialArea,
              initialCity: initialCity,
              title: title,
              manageSavedLocationsOnly: manageSavedLocationsOnly,
              onSelected: (res) => Navigator.of(ctx).pop(res),
            ),
          ),
        ),
      );
    }

    return showDialog<LocationSelectionResult>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960, maxHeight: 740),
          child: LocationPickerSheet(
            locationService: locationService,
            deviceLocationProvider: deviceLocationProvider,
            initialLatitude: initialLatitude,
            initialLongitude: initialLongitude,
            initialLabel: initialLabel,
            initialAddressLine: initialAddressLine,
            initialArea: initialArea,
            initialCity: initialCity,
            title: title,
            manageSavedLocationsOnly: manageSavedLocationsOnly,
            onSelected: (res) => Navigator.of(ctx).pop(res),
          ),
        ),
      ),
    );
  }

  @override
  State<LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends State<LocationPickerSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelCtrl;
  late final TextEditingController _latCtrl;
  late final TextEditingController _lngCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _areaCtrl;
  late final TextEditingController _cityCtrl;

  LocationService get _service =>
      widget.locationService ?? LocationService.instance;
  DeviceLocationProvider get _deviceLocation =>
      widget.deviceLocationProvider ?? const GeolocatorDeviceLocationProvider();

  List<SavedLocationModel> _savedLocations = const [];
  bool _loadingSaved = true;
  String? _savedError;

  String? _editingSavedId;
  bool _isDefault = false;
  bool _locatingGps = false;
  bool _saving = false;
  String? _gpsBanner;
  String? _formError;
  double? _pickedLat;
  double? _pickedLng;

  @override
  void initState() {
    super.initState();
    _pickedLat = widget.initialLatitude;
    _pickedLng = widget.initialLongitude;
    _labelCtrl = TextEditingController(text: widget.initialLabel ?? 'Pickup Spot');
    _latCtrl = TextEditingController(
      text: widget.initialLatitude != null
          ? widget.initialLatitude!.toStringAsFixed(6)
          : '',
    );
    _lngCtrl = TextEditingController(
      text: widget.initialLongitude != null
          ? widget.initialLongitude!.toStringAsFixed(6)
          : '',
    );
    _addressCtrl = TextEditingController(text: widget.initialAddressLine ?? '');
    _areaCtrl = TextEditingController(text: widget.initialArea ?? '');
    _cityCtrl = TextEditingController(text: widget.initialCity ?? '');
    _loadSavedLocations();
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _addressCtrl.dispose();
    _areaCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSavedLocations() async {
    setState(() {
      _loadingSaved = true;
      _savedError = null;
    });
    try {
      final list = await _service.fetchSavedLocations();
      if (!mounted) return;
      setState(() {
        _savedLocations = list;
        _loadingSaved = false;
      });
    } on LocationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _savedError = e.message;
        _loadingSaved = false;
      });
    }
  }

  void _applyCoordinates(double lat, double lng) {
    final cleanLat = double.parse(lat.toStringAsFixed(6));
    final cleanLng = double.parse(lng.toStringAsFixed(6));
    setState(() {
      _pickedLat = cleanLat;
      _pickedLng = cleanLng;
      _latCtrl.text = cleanLat.toStringAsFixed(6);
      _lngCtrl.text = cleanLng.toStringAsFixed(6);
      _formError = null;
    });
  }

  void _syncCoordsFromInputs() {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    if (lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180) {
      setState(() {
        _pickedLat = lat;
        _pickedLng = lng;
      });
    }
  }

  Future<void> _requestCurrentLocation() async {
    if (_locatingGps) return;
    setState(() {
      _locatingGps = true;
      _gpsBanner = null;
    });
    final res = await _deviceLocation.fetchCurrentPosition();
    if (!mounted) return;
    setState(() => _locatingGps = false);
    if (res.hasCoordinates) {
      _applyCoordinates(res.latitude!, res.longitude!);
      setState(() => _gpsBanner = 'Current coordinates captured on demand.');
    } else {
      setState(() {
        _gpsBanner =
            res.message ??
            'Location unavailable. Tap the map or enter coordinates manually.';
      });
    }
  }

  void _startEditingSaved(SavedLocationModel loc) {
    setState(() {
      _editingSavedId = loc.id;
      _labelCtrl.text = loc.label;
      _addressCtrl.text = loc.addressLine ?? '';
      _areaCtrl.text = loc.area ?? '';
      _cityCtrl.text = loc.city ?? '';
      _isDefault = loc.isDefault;
      _pickedLat = loc.latitude;
      _pickedLng = loc.longitude;
      _latCtrl.text = loc.latitude.toStringAsFixed(6);
      _lngCtrl.text = loc.longitude.toStringAsFixed(6);
      _formError = null;
    });
  }

  void _resetFormToNew() {
    setState(() {
      _editingSavedId = null;
      _isDefault = false;
      _formError = null;
    });
  }

  Future<void> _setSavedDefault(SavedLocationModel loc) async {
    try {
      await _service.setDefaultSavedLocation(loc.id);
      await _loadSavedLocations();
    } on LocationApiException catch (e) {
      if (!mounted) return;
      setState(() => _formError = e.message);
    }
  }

  Future<void> _deleteSaved(SavedLocationModel loc) async {
    try {
      await _service.deleteSavedLocation(loc.id);
      if (_editingSavedId == loc.id) _editingSavedId = null;
      await _loadSavedLocations();
    } on LocationApiException catch (e) {
      if (!mounted) return;
      setState(() => _formError = e.message);
    }
  }

  Future<void> _saveAndOptionallySelect({required bool returnResult}) async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final lat = double.parse(_latCtrl.text.trim());
    final lng = double.parse(_lngCtrl.text.trim());

    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final SavedLocationModel saved;
      if (_editingSavedId != null) {
        saved = await _service.updateSavedLocation(
          locationId: _editingSavedId!,
          label: _labelCtrl.text.trim(),
          latitude: lat,
          longitude: lng,
          addressLine: _addressCtrl.text.trim(),
          area: _areaCtrl.text.trim(),
          city: _cityCtrl.text.trim(),
          isDefault: _isDefault,
        );
      } else {
        saved = await _service.createSavedLocation(
          label: _labelCtrl.text.trim(),
          latitude: lat,
          longitude: lng,
          addressLine: _addressCtrl.text.trim(),
          area: _areaCtrl.text.trim(),
          city: _cityCtrl.text.trim(),
          isDefault: _isDefault,
        );
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editingSavedId = null;
      });
      await _loadSavedLocations();
      if (!mounted) return;
      if (returnResult) {
        _emitSelection(LocationSelectionResult.fromSaved(saved));
      }
    } on LocationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = e.message;
      });
    }
  }

  void _useUnsavedCoordinates() {
    if (!_formKey.currentState!.validate()) return;
    final lat = double.parse(_latCtrl.text.trim());
    final lng = double.parse(_lngCtrl.text.trim());
    _emitSelection(
      LocationSelectionResult(
        savedLocationId: _editingSavedId,
        label: _labelCtrl.text.trim(),
        addressLine: _addressCtrl.text.trim().isEmpty
            ? null
            : _addressCtrl.text.trim(),
        area: _areaCtrl.text.trim().isEmpty ? null : _areaCtrl.text.trim(),
        city: _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
        latitude: lat,
        longitude: lng,
        isDefault: _isDefault,
      ),
    );
  }

  void _emitSelection(LocationSelectionResult res) {
    if (widget.onSelected != null) {
      widget.onSelected!(res);
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(res);
    }
  }

  String? _validateLat(String? val) {
    final parsed = double.tryParse((val ?? '').trim());
    if (parsed == null || !parsed.isFinite || parsed < -90 || parsed > 90) {
      return 'Latitude (-90 to 90)';
    }
    return null;
  }

  String? _validateLng(String? val) {
    final parsed = double.tryParse((val ?? '').trim());
    if (parsed == null || !parsed.isFinite || parsed < -180 || parsed > 180) {
      return 'Longitude (-180 to 180)';
    }
    return null;
  }

  Widget _buildMapColumn(double mapHeight) {
    final marker = (_pickedLat != null && _pickedLng != null)
        ? [
            KabadiMapMarkerData(
              id: 'picked_point',
              title: _labelCtrl.text.trim().isEmpty
                  ? 'Selected Point'
                  : _labelCtrl.text.trim(),
              subtitle: [
                _areaCtrl.text.trim(),
                _cityCtrl.text.trim(),
              ].where((s) => s.isNotEmpty).join(', '),
              roleTag: 'picker',
              latitude: _pickedLat,
              longitude: _pickedLng,
              locationPrecision: 'exact',
            ),
          ]
        : const <KabadiMapMarkerData>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Tap map to pin or enter coordinates',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
            OutlinedButton.icon(
              style: AdaptiveButtonStyles.inlineOutlined,
              onPressed: _locatingGps ? null : _requestCurrentLocation,
              icon: _locatingGps
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 17),
              label: Text(
                _locatingGps ? 'Locating...' : 'Use Current Location',
              ),
            ),
          ],
        ),
        if (_gpsBanner != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _pickedLat != null && _gpsBanner!.contains('captured')
                  ? AppColors.successContainer
                  : AppColors.warningContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _gpsBanner!,
              style: TextStyle(fontSize: AppTypography.of(context).secondary),
            ),
          ),
        ],
        const SizedBox(height: 10),
        KabadiMapView(
          height: mapHeight,
          markers: marker,
          initialLatitude: _pickedLat,
          initialLongitude: _pickedLng,
          onMapTap: (latLng) =>
              _applyCoordinates(latLng.latitude, latLng.longitude),
        ),
        const SizedBox(height: 12),
        _buildSavedLocationsSection(),
      ],
    );
  }

  Widget _buildSavedLocationsSection() {
    final typography = AppTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Saved Locations (${_savedLocations.length})',
                style: TextStyle(
                  fontSize: typography.cardHeading,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh saved locations',
              onPressed: _loadingSaved ? null : _loadSavedLocations,
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
          ],
        ),
        if (_loadingSaved)
          const MapLoadingState(height: 96, message: 'Loading saved locations...')
        else if (_savedError != null)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _savedError!,
              style: TextStyle(
                color: AppColors.error,
                fontSize: typography.secondary,
              ),
            ),
          )
        else if (_savedLocations.isEmpty)
          Text(
            'No saved locations yet. Save one using the form for faster reuse.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: typography.secondary,
            ),
          )
        else
          ..._savedLocations.map(
            (loc) => Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: loc.isDefault
                    ? AppColors.secondaryLight.withValues(alpha: 0.55)
                    : AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: loc.isDefault
                      ? AppColors.primary
                      : AppColors.borderLight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          loc.label,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: typography.body,
                          ),
                        ),
                      ),
                      if (loc.isDefault)
                        Chip(
                          label: const Text('Default'),
                          backgroundColor: AppColors.successContainer,
                          labelStyle: TextStyle(
                            fontSize: typography.statusChip,
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    loc.shortSubtitle,
                    style: TextStyle(
                      fontSize: typography.secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (!widget.manageSavedLocationsOnly)
                        ElevatedButton(
                          style: AdaptiveButtonStyles.inlinePrimary,
                          onPressed: () => _emitSelection(
                            LocationSelectionResult.fromSaved(loc),
                          ),
                          child: const Text('Use'),
                        ),
                      if (!loc.isDefault)
                        OutlinedButton(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: () => _setSavedDefault(loc),
                          child: const Text('Set Default'),
                        ),
                      OutlinedButton(
                        style: AdaptiveButtonStyles.inlineOutlined,
                        onPressed: () => _startEditingSaved(loc),
                        child: const Text('Edit'),
                      ),
                      TextButton(
                        onPressed: () => _deleteSaved(loc),
                        child: const Text(
                          'Delete',
                          style: TextStyle(color: AppColors.error),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFormColumn() {
    final typography = AppTypography.of(context);
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _editingSavedId != null
                      ? 'Edit Saved Location'
                      : 'Location Details & Coordinates',
                  style: TextStyle(
                    fontSize: typography.cardHeading,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_editingSavedId != null)
                TextButton(
                  onPressed: _resetFormToNew,
                  child: const Text('New Location'),
                ),
            ],
          ),
          if (_formError != null) ...[
            const SizedBox(height: 6),
            Text(
              _formError!,
              style: TextStyle(
                color: AppColors.error,
                fontSize: typography.secondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          TextFormField(
            controller: _labelCtrl,
            decoration: const InputDecoration(
              labelText: 'Location Label',
              hintText: 'Home, Warehouse, Facility Gate',
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a label' : null,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _latCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Latitude'),
                  validator: _validateLat,
                  onChanged: (_) => _syncCoordsFromInputs(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _lngCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Longitude'),
                  validator: _validateLng,
                  onChanged: (_) => _syncCoordsFromInputs(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _addressCtrl,
            decoration: const InputDecoration(
              labelText: 'Address Line (optional)',
              hintText: 'Building, Street, Landmark',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _areaCtrl,
                  decoration: const InputDecoration(labelText: 'Area'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _cityCtrl,
                  decoration: const InputDecoration(labelText: 'City'),
                ),
              ),
            ],
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Set as default location'),
            value: _isDefault,
            onChanged: (v) => setState(() => _isDefault = v ?? false),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!widget.manageSavedLocationsOnly)
                OutlinedButton(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: _saving ? null : _useUnsavedCoordinates,
                  child: const Text('Use Coordinates Only'),
                ),
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: _saving
                    ? null
                    : () => _saveAndOptionallySelect(
                        returnResult: !widget.manageSavedLocationsOnly,
                      ),
                icon: const Icon(Icons.bookmark_added_outlined, size: 18),
                label: Text(
                  _saving
                      ? 'Saving...'
                      : (_editingSavedId != null
                            ? 'Update Saved Location'
                            : (widget.manageSavedLocationsOnly
                                  ? 'Save Location'
                                  : 'Save & Use Location')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final typography = AppTypography.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool split = constraints.maxWidth >= 780;
        final double mapHeight = split ? 280 : 220;

        return Material(
          color: AppColors.background,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    const Icon(Icons.map_outlined, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: typography.sectionHeading,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close location picker',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppConstants.spacingMd),
                  child: split
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 6, child: _buildMapColumn(mapHeight)),
                            const SizedBox(width: 18),
                            Expanded(flex: 5, child: _buildFormColumn()),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildFormColumn(),
                            const SizedBox(height: 16),
                            _buildMapColumn(mapHeight),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
