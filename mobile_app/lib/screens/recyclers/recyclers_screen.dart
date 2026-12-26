import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/maps/kabadi_map_view.dart';
import '../../widgets/maps/location_picker_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../pickups/pickups_screen.dart';

class _SampleDemoPartner {
  final String name;
  final String neighborhood;
  final String operatingHours;
  final List<String> acceptedCategories;
  final bool doorstepPickup;

  const _SampleDemoPartner({
    required this.name,
    required this.neighborhood,
    required this.operatingHours,
    required this.acceptedCategories,
    required this.doorstepPickup,
  });
}

/// Live Recycler Directory backed by GET /api/v1/recyclers.
///
/// Authenticated sessions always display live database state (including honest
/// empty/error/retry states). An explicitly labelled offline sample directory is
/// reserved strictly for unauthenticated offline preview.
class RecyclersScreen extends StatefulWidget {
  final EcosystemService? ecosystemService;
  final bool embeddedInShell;

  const RecyclersScreen({
    super.key,
    this.ecosystemService,
    this.embeddedInShell = false,
  });

  @override
  State<RecyclersScreen> createState() => _RecyclersScreenState();
}

class _RecyclersScreenState extends State<RecyclersScreen> {
  static const List<String> _filters = [
    'All',
    'Plastic',
    'Metal',
    'Paper',
    'E-Waste',
    'Glass',
  ];

  static const List<_SampleDemoPartner> _offlineSamplePartners = [
    _SampleDemoPartner(
      name: 'GreenCycle Scrap Hub',
      neighborhood: 'Kothrud Sector 4',
      operatingHours: '9:00 AM – 7:30 PM',
      acceptedCategories: ['Plastic', 'Paper', 'Metals'],
      doorstepPickup: true,
    ),
    _SampleDemoPartner(
      name: 'Swachh E-Waste & Metals',
      neighborhood: 'Shivajinagar Industrial Estate',
      operatingHours: '10:00 AM – 6:30 PM',
      acceptedCategories: ['E-Waste', 'Metals'],
      doorstepPickup: true,
    ),
    _SampleDemoPartner(
      name: 'Sahyadri Paper & Glass Co-op',
      neighborhood: 'Karve Nagar Main Road',
      operatingHours: '8:30 AM – 6:00 PM',
      acceptedCategories: ['Paper', 'Glass', 'Plastic'],
      doorstepPickup: false,
    ),
  ];

  EcosystemService get _service =>
      widget.ecosystemService ?? EcosystemService.instance;

  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'All';
  String _searchQuery = '';
  bool _verifiedOnly = false;
  bool _sortByDistance = false;
  bool _showMap = false;
  String? _selectedMapRecyclerId;

  bool _isLoading = true;
  bool _isUsingOfflineDemo = false;
  String? _errorMessage;
  List<RecyclerProfileModel> _liveRecyclers = [];
  final Set<String> _requestedDemoPartners = <String>{};

  @override
  void initState() {
    super.initState();
    _loadRecyclers();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadRecyclers() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final items = await _service.fetchRecyclers(
        verifiedOnly: _verifiedOnly,
        sortBy: _sortByDistance ? 'distance' : null,
      );
      if (!mounted) return;
      setState(() {
        _liveRecyclers = items;
        _isUsingOfflineDemo = false;
        _isLoading = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      if (!AuthService.instance.isAuthenticated) {
        setState(() {
          _liveRecyclers = [];
          _isUsingOfflineDemo = true;
          _errorMessage = e.message;
          _isLoading = false;
        });
      } else {
        setState(() {
          _liveRecyclers = [];
          _isUsingOfflineDemo = false;
          _errorMessage = e.message;
          _isLoading = false;
        });
      }
    }
  }

  List<RecyclerProfileModel> get _filteredLive {
    final q = _searchQuery.trim().toLowerCase();
    return _liveRecyclers.where((r) {
      final matchesFilter =
          _selectedFilter == 'All' ||
          r.acceptedCategories.any(
            (c) => c.toLowerCase().contains(_selectedFilter.toLowerCase()),
          );
      final matchesQuery =
          q.isEmpty ||
          r.facilityName.toLowerCase().contains(q) ||
          (r.city ?? '').toLowerCase().contains(q) ||
          (r.area ?? '').toLowerCase().contains(q) ||
          r.acceptedCategories.any((c) => c.toLowerCase().contains(q));
      return matchesFilter && matchesQuery;
    }).toList();
  }

  List<_SampleDemoPartner> get _filteredDemo {
    final q = _searchQuery.trim().toLowerCase();
    return _offlineSamplePartners.where((p) {
      final matchesFilter =
          _selectedFilter == 'All' ||
          p.acceptedCategories.any(
            (c) => c.toLowerCase().contains(_selectedFilter.toLowerCase()),
          );
      final matchesQuery =
          q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          p.neighborhood.toLowerCase().contains(q) ||
          p.acceptedCategories.any((c) => c.toLowerCase().contains(q));
      return matchesFilter && matchesQuery;
    }).toList();
  }

  Future<void> _openFacilityManagementSheet() async {
    RecyclerProfileModel? existing;
    List<RecyclerBatchModel> batches = [];
    List<PickupRequestModel> linkablePickups = [];
    try {
      existing = await _service.fetchMyRecyclerProfile();
      batches = await _service.fetchRecyclerBatches();
      try {
        final pickups = await _service.fetchPickups();
        final linkedIds = batches
            .map((b) => b.pickupId)
            .whereType<String>()
            .toSet();
        linkablePickups = pickups
            .where(
              (p) =>
                  (p.status == 'collected' || p.status == 'completed') &&
                  !linkedIds.contains(p.id),
            )
            .toList();
      } on EcosystemException {
        linkablePickups = [];
      }
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
      return;
    }
    if (!mounted) return;

    final nameCtrl = TextEditingController(text: existing?.facilityName ?? '');
    final cityCtrl = TextEditingController(text: existing?.city ?? '');
    final areaCtrl = TextEditingController(text: existing?.area ?? '');
    final addressCtrl = TextEditingController(text: existing?.addressLine ?? '');
    double? facilityLat = existing?.latitude;
    double? facilityLng = existing?.longitude;
    String? savedLocationId;
    final hoursCtrl = TextEditingController(
      text: existing?.operatingHours ?? '9:00 AM - 6:00 PM',
    );
    final licenseCtrl = TextEditingController(
      text: existing?.licenseNumber ?? '',
    );
    final catsCtrl = TextEditingController(
      text: (existing?.acceptedCategories.isNotEmpty ?? false)
          ? existing!.acceptedCategories.join(', ')
          : 'Plastic, Metal',
    );
    bool doorstep = existing?.doorstepPickup ?? true;
    String verificationStatus =
        existing?.verificationStatus ?? 'submitted';
    String? adminRemarks = existing?.adminRemarks;
    bool hasEvidence = existing?.hasEvidence ?? false;
    final batchCatCtrl = TextEditingController(text: 'Plastic');
    final batchWeightCtrl = TextEditingController();
    String? selectedPickupId;
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) => ResponsiveBottomSheet(
            disposeOnUnmount: [
              nameCtrl,
              cityCtrl,
              areaCtrl,
              addressCtrl,
              hoursCtrl,
              licenseCtrl,
              catsCtrl,
              batchCatCtrl,
              batchWeightCtrl,
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'My Recycling Facility Profile',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                      ),
                      Chip(
                        label: Text(verificationStatus.toUpperCase()),
                        backgroundColor: verificationStatus == 'verified'
                            ? AppColors.successContainer
                            : verificationStatus == 'rejected'
                                ? AppColors.errorContainer
                                : AppColors.warningContainer,
                      ),
                    ],
                  ),
                  if (adminRemarks != null && adminRemarks!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: verificationStatus == 'rejected'
                            ? AppColors.errorContainer
                            : AppColors.secondaryLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Admin Review Note: $adminRemarks',
                        style: TextStyle(
                          fontSize: AppTypography.of(ctx).secondary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Facility Name',
                    ),
                  ),
                  const SizedBox(height: 8),
                  AdaptiveFormPair(
                    gap: 10,
                    splitMinWidth: 420,
                    first: TextField(
                      controller: cityCtrl,
                      decoration: const InputDecoration(labelText: 'City'),
                    ),
                    second: TextField(
                      controller: areaCtrl,
                      decoration: const InputDecoration(labelText: 'Area'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Facility Address Line',
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final res = await LocationPickerSheet.show(
                        ctx,
                        initialLatitude: facilityLat,
                        initialLongitude: facilityLng,
                        initialLabel: nameCtrl.text.trim().isEmpty
                            ? 'Recycling Facility'
                            : nameCtrl.text.trim(),
                        initialAddressLine: addressCtrl.text.trim(),
                        initialArea: areaCtrl.text.trim(),
                        initialCity: cityCtrl.text.trim(),
                        title: 'Select Facility Map Location',
                      );
                      if (res == null) return;
                      setSheetState(() {
                        savedLocationId = res.savedLocationId;
                        facilityLat = res.latitude;
                        facilityLng = res.longitude;
                        if (res.city != null && res.city!.isNotEmpty) {
                          cityCtrl.text = res.city!;
                        }
                        if (res.area != null && res.area!.isNotEmpty) {
                          areaCtrl.text = res.area!;
                        }
                        if (res.addressLine != null &&
                            res.addressLine!.isNotEmpty) {
                          addressCtrl.text = res.addressLine!;
                        }
                      });
                    },
                    icon: const Icon(Icons.location_on_outlined, size: 18),
                    label: Text(
                      facilityLat != null && facilityLng != null
                          ? 'Facility Pin: ${facilityLat!.toStringAsFixed(4)}, ${facilityLng!.toStringAsFixed(4)}'
                          : 'Set Facility Pin on KabadiMap',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: catsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Accepted Categories (comma-separated)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: hoursCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Operating Hours',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: licenseCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Authorization / Pollution Board License No.',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Doorstep Pickup Available'),
                    value: doorstep,
                    onChanged: (v) => setSheetState(() => doorstep = v),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (nameCtrl.text.trim().length < 2) return;
                                setSheetState(() => saving = true);
                                try {
                                  final updated = await _service
                                      .upsertMyRecyclerProfile(
                                        facilityName: nameCtrl.text.trim(),
                                        city: cityCtrl.text.trim(),
                                        area: areaCtrl.text.trim(),
                                        addressLine: addressCtrl.text.trim(),
                                        savedLocationId: savedLocationId,
                                        latitude: savedLocationId == null
                                            ? facilityLat
                                            : null,
                                        longitude: savedLocationId == null
                                            ? facilityLng
                                            : null,
                                        acceptedCategories: catsCtrl.text
                                            .split(',')
                                            .map((s) => s.trim())
                                            .where((s) => s.isNotEmpty)
                                            .toList(),
                                        operatingHours: hoursCtrl.text.trim(),
                                        doorstepPickup: doorstep,
                                        licenseNumber: licenseCtrl.text.trim(),
                                      );
                                  setSheetState(() {
                                    saving = false;
                                    verificationStatus =
                                        updated.verificationStatus;
                                    adminRemarks = updated.adminRemarks;
                                    hasEvidence = updated.hasEvidence;
                                  });
                                  await _loadRecyclers();
                                } on EcosystemException catch (e) {
                                  setSheetState(() => saving = false);
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(e.message),
                                      backgroundColor: AppColors.error,
                                    ),
                                  );
                                }
                              },
                        child: Text(
                          saving ? 'Saving...' : 'Save Facility Profile',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: saving
                            ? null
                            : () async {
                                final picker = ImagePicker();
                                final xfile = await picker.pickImage(
                                  source: ImageSource.gallery,
                                );
                                if (xfile == null) return;
                                setSheetState(() => saving = true);
                                try {
                                  final bytes = await xfile.readAsBytes();
                                  final updated = await _service
                                      .uploadRecyclerEvidence(
                                        bytes: bytes,
                                        fileName: xfile.name,
                                      );
                                  setSheetState(() {
                                    saving = false;
                                    hasEvidence = updated.hasEvidence;
                                    verificationStatus =
                                        updated.verificationStatus;
                                  });
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Verification evidence uploaded securely for Admin review.',
                                        ),
                                      ),
                                    );
                                  }
                                } on EcosystemException catch (e) {
                                  setSheetState(() => saving = false);
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(e.message),
                                      backgroundColor: AppColors.error,
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(Icons.upload_file_rounded, size: 17),
                        label: Text(
                          verificationStatus == 'verified' && hasEvidence
                              ? 'License Verified (Replace if Updated)'
                              : (hasEvidence
                                    ? 'Replace Verification Document'
                                    : 'Upload License Evidence'),
                        ),
                      ),
                    ],
                  ),
                  if (verificationStatus == 'verified') ...[
                    const SizedBox(height: 8),
                    Text(
                      'One-time verification approved. Your facility is automatically eligible for all compatible Collector auctions without re-uploading documents.',
                      style: TextStyle(
                        fontSize: AppTypography.of(ctx).secondary,
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const Divider(height: 24),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          Navigator.of(context).push(
                            PageTransitions.slideFadeRoute(
                              const AuctionsScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.gavel_rounded, size: 16),
                        label: const Text('Collector Auctions'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          Navigator.of(context).push(
                            PageTransitions.slideFadeRoute(
                              const PickupsScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.receipt_long_outlined, size: 16),
                        label: const Text('Intake Pickups & Transactions'),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Text(
                    'Facility Batches (${batches.length})',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (linkablePickups.isNotEmpty) ...[
                    DropdownButtonFormField<String?>(
                      initialValue: selectedPickupId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Link Verified Pickup (optional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Manual intake batch (no pickup link)'),
                        ),
                        ...linkablePickups.map(
                          (p) => DropdownMenuItem<String?>(
                            value: p.id,
                            child: Text(
                              '${p.listingTitle ?? p.listingCategory ?? p.id} • ${(p.actualWeightKg ?? 0).toStringAsFixed(1)} kg (${p.status})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        setSheetState(() {
                          selectedPickupId = v;
                          if (v != null) {
                            final match = linkablePickups.firstWhere(
                              (p) => p.id == v,
                            );
                            if (match.listingCategory != null &&
                                match.listingCategory!.isNotEmpty) {
                              batchCatCtrl.text = match.listingCategory!;
                            }
                            if (match.actualWeightKg != null &&
                                match.actualWeightKg! > 0) {
                              batchWeightCtrl.text = match.actualWeightKg!
                                  .toStringAsFixed(1);
                            }
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  AdaptiveFormPair(
                    gap: 10,
                    splitMinWidth: 420,
                    first: TextField(
                      controller: batchCatCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Material',
                      ),
                    ),
                    second: TextField(
                      controller: batchWeightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Kg'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final w = double.tryParse(batchWeightCtrl.text.trim());
                      if (w == null ||
                          w <= 0 ||
                          batchCatCtrl.text.trim().length < 2) {
                        return;
                      }
                      try {
                        final created = await _service.createRecyclerBatch(
                          materialCategory: batchCatCtrl.text.trim(),
                          intakeWeightKg: w,
                          pickupId: selectedPickupId,
                        );
                        setSheetState(() {
                          batches = [created, ...batches];
                          if (selectedPickupId != null) {
                            linkablePickups = linkablePickups
                                .where((p) => p.id != selectedPickupId)
                                .toList();
                            selectedPickupId = null;
                          }
                          batchWeightCtrl.clear();
                        });
                      } on EcosystemException catch (e) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(e.message),
                            backgroundColor: AppColors.error,
                          ),
                        );
                      }
                    },
                    child: const Text('Record Intake Batch'),
                  ),
                  ...batches.map(
                    (b) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${b.materialCategory} • ${b.intakeWeightKg.toStringAsFixed(1)} kg',
                      ),
                      subtitle: Text(
                        b.pickupId != null
                            ? 'Stage: ${b.processingStage} • Pickup Linked'
                            : 'Stage: ${b.processingStage}',
                      ),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Update processing stage',
                        onSelected: (stage) async {
                          try {
                            final upd = await _service.updateRecyclerBatchStage(
                              batchId: b.id,
                              stage: stage,
                            );
                            setSheetState(() {
                              batches = batches
                                  .map((x) => x.id == upd.id ? upd : x)
                                  .toList();
                            });
                          } on EcosystemException catch (e) {
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(e.message),
                                backgroundColor: AppColors.error,
                              ),
                            );
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'quality_inspected',
                            child: Text('Quality Inspected'),
                          ),
                          PopupMenuItem(
                            value: 'sorting',
                            child: Text('Sorting'),
                          ),
                          PopupMenuItem(
                            value: 'processed',
                            child: Text('Mark Processed'),
                          ),
                          PopupMenuItem(
                            value: 'recycled_recovered',
                            child: Text('Recycled / Recovered'),
                          ),
                          PopupMenuItem(
                            value: 'dispatched',
                            child: Text('Dispatched'),
                          ),
                          PopupMenuItem(
                            value: 'rejected_disposed',
                            child: Text('Rejected / Disposed'),
                          ),
                        ],
                        child: const Chip(label: Text('Stage ▾')),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final canManageFacility =
        user != null &&
        (user.role == UserRole.recycler || user.role == UserRole.admin);
    final liveItems = _filteredLive;
    final demoItems = _filteredDemo;
    final suppressInnerAppBar =
        widget.embeddedInShell && ScreenSize.of(context) != ScreenSize.mobile;

    final bodyContent = SafeArea(
      child: ResponsivePageContainer(
        desktopMaxWidth: AppConstants.desktopMaxWidth,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            if (suppressInnerAppBar)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (canManageFacility) ...[
                      OutlinedButton.icon(
                        style: AdaptiveButtonStyles.inlineOutlined,
                        onPressed: _openFacilityManagementSheet,
                        icon: const Icon(Icons.factory_outlined, size: 18),
                        label: const Text('My Facility'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    IconButton.outlined(
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: _isLoading ? null : _loadRecyclers,
                      tooltip: 'Refresh Directory',
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isUsingOfflineDemo)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryLight,
                        borderRadius: BorderRadius.circular(
                          AppConstants.radiusMd,
                        ),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Sample Recycler Directory (Demo Data) — Live partner geolocation will sync from PostgreSQL.',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (AuthService.instance.isAuthenticated)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          label: const Text('Verified Only'),
                          selected: _verifiedOnly,
                          onSelected: (v) {
                            setState(() => _verifiedOnly = v);
                            _loadRecyclers();
                          },
                        ),
                        FilterChip(
                          avatar: const Icon(Icons.map_outlined, size: 16),
                          label: const Text('Map View'),
                          selected: _showMap,
                          onSelected: (v) => setState(() => _showMap = v),
                        ),
                        FilterChip(
                          avatar: const Icon(Icons.near_me_outlined, size: 16),
                          label: const Text('Nearest First'),
                          selected: _sortByDistance,
                          onSelected: (v) {
                            setState(() => _sortByDistance = v);
                            _loadRecyclers();
                          },
                        ),
                        Text(
                          'Live directory (${_liveRecyclers.length} registered)',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search by recycler, area, or material...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                      ),
                      onChanged: (value) {
                        setState(() => _searchQuery = value);
                      },
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 52,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _filters.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final filter = _filters[index];
                          final selected = filter == _selectedFilter;
                          return ChoiceChip(
                            label: Text(filter),
                            selected: selected,
                            onSelected: (_) {
                              setState(() => _selectedFilter = filter);
                            },
                            selectedColor: AppColors.primary,
                            backgroundColor: Colors.white,
                            labelStyle: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _isLoading
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: Column(
                          children: [
                            LinearProgressIndicator(minHeight: 3),
                            SizedBox(height: 12),
                          ],
                        ),
                      )
                    : _isUsingOfflineDemo
                    ? RefreshIndicator(
                        onRefresh: _loadRecyclers,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            4,
                            4,
                            4,
                            widget.embeddedInShell
                                ? AppConstants.floatingOverlayBottomClearance
                                : 24,
                          ),
                          children: [
                            if (_showMap) ...[
                              KabadiMapView(
                                height:
                                    ScreenSize.of(context) == ScreenSize.desktop
                                    ? 320
                                    : 240,
                                markers: liveItems
                                    .map((r) => r.toMapMarkerData())
                                    .toList(),
                                selectedMarkerId: _selectedMapRecyclerId,
                                onMarkerTap: (m) => setState(
                                  () => _selectedMapRecyclerId = m.id,
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            ResponsiveGrid(
                              mobileColumns: 1,
                              tabletColumns: 2,
                              desktopColumns: 3,
                              children: demoItems
                                  .map((item) => _buildDemoCard(item))
                                  .toList(),
                            ),
                          ],
                        ),
                      )
                    : _errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                size: 44,
                                color: AppColors.error,
                              ),
                              const SizedBox(height: 10),
                              Text(_errorMessage!, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              ElevatedButton(
                                style: AdaptiveButtonStyles.inlinePrimary,
                                onPressed: _loadRecyclers,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : liveItems.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'No registered recyclers match this filter yet.',
                                style: Theme.of(context).textTheme.bodyMedium,
                                textAlign: TextAlign.center,
                              ),
                              if (_selectedFilter != 'All' ||
                                  _searchQuery.isNotEmpty ||
                                  _verifiedOnly) ...[
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  style: AdaptiveButtonStyles.inlineOutlined,
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _selectedFilter = 'All';
                                      _searchQuery = '';
                                      _verifiedOnly = false;
                                    });
                                    _loadRecyclers();
                                  },
                                  icon: const Icon(
                                    Icons.filter_alt_off_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Clear Filters'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadRecyclers,
                        child: ListView(
                          padding: EdgeInsets.fromLTRB(
                            4,
                            4,
                            4,
                            widget.embeddedInShell
                                ? AppConstants.floatingOverlayBottomClearance
                                : 24,
                          ),
                          children: [
                            if (_showMap) ...[
                              KabadiMapView(
                                height:
                                    ScreenSize.of(context) == ScreenSize.desktop
                                    ? 320
                                    : 240,
                                markers: liveItems
                                    .map((r) => r.toMapMarkerData())
                                    .toList(),
                                selectedMarkerId: _selectedMapRecyclerId,
                                onMarkerTap: (m) => setState(
                                  () => _selectedMapRecyclerId = m.id,
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            ResponsiveGrid(
                              mobileColumns: 1,
                              tabletColumns: 2,
                              desktopColumns: 3,
                              children: liveItems
                                  .map((item) => _buildLiveCard(item))
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      );

    if (suppressInnerAppBar) {
      return Theme(
        data: AppTheme.themeForContext(context),
        child: Material(
          color: AppColors.background,
          child: bodyContent,
        ),
      );
    }

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Verified Recyclers'),
          actions: [
            if (canManageFacility)
              TextButton.icon(
                onPressed: _openFacilityManagementSheet,
                icon: const Icon(Icons.factory_outlined, size: 18),
                label: const Text('My Facility'),
              ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _isLoading ? null : _loadRecyclers,
              tooltip: 'Refresh Directory',
            ),
          ],
        ),
        body: bodyContent,
      ),
    );
  }

  Widget _buildLiveCard(RecyclerProfileModel recycler) {
    final location = [
      recycler.area,
      recycler.city,
    ].where((s) => s != null && s.isNotEmpty).join(', ');

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recycler.facilityName,
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (location.isNotEmpty)
                      Text(
                        location,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    if (recycler.distanceKm != null)
                      Text(
                        '${recycler.distanceKm!.toStringAsFixed(1)} km away',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).statusChip,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                  ],
                ),
              ),
              Chip(
                label: Text(
                  recycler.isVerified ? 'Verified' : 'Pending Review',
                ),
                backgroundColor: recycler.isVerified
                    ? AppColors.successContainer
                    : AppColors.warningContainer,
                labelStyle: TextStyle(
                  fontSize: AppTypography.of(context).statusChip,
                  fontWeight: FontWeight.w700,
                  color: recycler.isVerified
                      ? AppColors.primaryDark
                      : const Color(0xFF92400E),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: recycler.acceptedCategories
                .map(
                  (c) => Chip(
                    label: Text(c),
                    backgroundColor: AppColors.surfaceVariant,
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              if (recycler.operatingHours != null &&
                  recycler.operatingHours!.isNotEmpty)
                Text('Hours: ${recycler.operatingHours}'),
              Text(
                recycler.doorstepPickup
                    ? 'Doorstep Pickup'
                    : 'Facility Drop-off',
              ),
            ],
          ),
          if (AuthService.instance.currentUser == null ||
              AuthService.instance.currentUser!.role == UserRole.household) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: AdaptiveButtonStyles.inlineOutlined,
              onPressed: () => Navigator.of(context).push(
                PageTransitions.slideFadeRoute(
                  WasteListingsScreen(
                    prefillCategory: recycler.acceptedCategories.isNotEmpty
                        ? recycler.acceptedCategories.first
                        : null,
                  ),
                ),
              ),
              icon: const Icon(Icons.add_box_outlined, size: 17),
              label: const Text('Post Scrap Listing'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDemoCard(_SampleDemoPartner partner) {
    final isRequested = _requestedDemoPartners.contains(partner.name);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            partner.name,
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            partner.neighborhood,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: partner.acceptedCategories
                .map(
                  (c) => Chip(
                    label: Text(c),
                    backgroundColor: AppColors.surfaceVariant,
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          AppButton(
            text: isRequested
                ? 'Pickup Requested (Demo)'
                : 'Request Pickup (Demo)',
            icon: isRequested
                ? Icons.check_circle_outline_rounded
                : Icons.local_shipping_outlined,
            type: isRequested ? AppButtonType.outlined : AppButtonType.primary,
            onPressed: isRequested
                ? null
                : () {
                    setState(() => _requestedDemoPartners.add(partner.name));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Demo pickup request logged for ${partner.name}. Live booking requires backend integration.',
                        ),
                      ),
                    );
                  },
          ),
        ],
      ),
    );
  }
}
