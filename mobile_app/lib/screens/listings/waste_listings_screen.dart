import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/listing_service.dart';
import '../../services/waste_image_picker_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/maps/kabadi_map_view.dart';
import '../../widgets/maps/location_picker_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../auth/login_screen.dart';
import '../pickups/pickups_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';

/// Household & Collector waste listings screen backed by /api/v1/listings.
class WasteListingsScreen extends StatefulWidget {
  final ListingService? listingService;
  final EcosystemService? ecosystemService;
  final WasteImagePickerService? imagePickerService;
  final String? prefillTitle;
  final String? prefillCategory;
  final double? prefillWeightKg;
  final String? prefillScanId;

  const WasteListingsScreen({
    super.key,
    this.listingService,
    this.ecosystemService,
    this.imagePickerService,
    this.prefillTitle,
    this.prefillCategory,
    this.prefillWeightKg,
    this.prefillScanId,
  });

  @override
  State<WasteListingsScreen> createState() => _WasteListingsScreenState();
}

class _WasteListingsScreenState extends State<WasteListingsScreen> {
  static const List<String> _categories = [
    'Plastic',
    'Paper & Cardboard',
    'Metal',
    'Glass',
    'E-Waste',
    'Organic',
  ];

  static const List<String> _conditions = ['clean', 'mixed', 'contaminated'];

  ListingService get _service =>
      widget.listingService ?? ListingService.instance;
  EcosystemService get _ecosystem =>
      widget.ecosystemService ?? EcosystemService.instance;

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'All';
  bool _openOnly = false;
  bool _sortByDistance = false;
  bool _showMap = false;
  String? _selectedMapListingId;

  List<WasteListingModel> _listings = [];
  Set<String> _activePickupListingIds = {};
  final Set<String> _requestingPickupIds = {};
  WasteListingModel? _recentlyCreatedListing;
  String? _duplicateScanNotice;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() => _searchQuery = _searchCtrl.text.trim().toLowerCase());
    });
    if (AuthService.instance.isAuthenticated) {
      _loadInitialAndPrefill();
    }
  }

  Future<void> _loadInitialAndPrefill() async {
    await _loadListings();
    if (!mounted) return;
    if (widget.prefillTitle != null ||
        widget.prefillCategory != null ||
        widget.prefillWeightKg != null ||
        widget.prefillScanId != null) {
      final scanId = widget.prefillScanId;
      final hasExistingForScan =
          scanId != null &&
          _listings.any(
            (item) =>
                item.aiScanId == scanId &&
                item.status != ListingStatus.cancelled,
          );
      if (hasExistingForScan) {
        setState(() {
          _duplicateScanNotice =
              'A listing is already active for this AI scan ($scanId). Manage it below instead of creating a duplicate.';
        });
        return;
      }
      _openListingEditorSheet(
        prefillTitle: widget.prefillTitle,
        prefillCategory: widget.prefillCategory,
        prefillWeightKg: widget.prefillWeightKg,
        prefillScanId: widget.prefillScanId,
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<WasteListingModel> get _filteredListings {
    return _listings.where((item) {
      if (_openOnly && item.status != ListingStatus.open) return false;
      if (_selectedCategory != 'All' &&
          !item.category.toLowerCase().contains(
            _selectedCategory.toLowerCase(),
          )) {
        return false;
      }
      if (_searchQuery.isEmpty) return true;
      return item.title.toLowerCase().contains(_searchQuery) ||
          item.category.toLowerCase().contains(_searchQuery) ||
          (item.city ?? '').toLowerCase().contains(_searchQuery) ||
          (item.area ?? '').toLowerCase().contains(_searchQuery);
    }).toList();
  }

  Future<void> _loadListings() async {
    if (!AuthService.instance.isAuthenticated) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final items = await _service.fetchListings(
        sortBy: _sortByDistance ? 'distance' : null,
      );
      Set<String> activePickupIds = {};
      try {
        final pickups = await _ecosystem.fetchPickups();
        activePickupIds = pickups
            .where((p) => p.status != 'cancelled' && p.status != 'rejected')
            .map((p) => p.listingId)
            .toSet();
      } catch (_) {
        // Keep listings usable if pickup sync fails or is unmocked in unit tests.
      }
      if (!mounted) return;
      setState(() {
        _listings = items;
        _activePickupListingIds = activePickupIds;
        _isLoading = false;
      });
    } on ListingException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    }
  }

  String _resolvePrefillCategory(String? raw) {
    if (raw == null || raw.trim().isEmpty) return _categories.first;
    final lower = raw.toLowerCase();
    if (lower.contains('e-waste') ||
        lower.contains('ewaste') ||
        lower.contains('electronic') ||
        lower.contains('battery')) {
      return 'E-Waste';
    }
    if (lower.contains('pet') ||
        lower.contains('hdpe') ||
        lower.contains('plastic')) {
      return 'Plastic';
    }
    if (lower.contains('copper') ||
        lower.contains('iron') ||
        lower.contains('alum') ||
        lower.contains('metal')) {
      return 'Metal';
    }
    if (lower.contains('cardboard') || lower.contains('paper')) {
      return 'Paper & Cardboard';
    }
    if (lower.contains('glass')) return 'Glass';
    if (lower.contains('organic') || lower.contains('biodegradable')) {
      return 'Organic';
    }
    for (final c in _categories) {
      if (c.toLowerCase().contains(lower) || lower.contains(c.toLowerCase())) {
        return c;
      }
    }
    return _categories.first;
  }

  Future<void> _openListingEditorSheet({
    WasteListingModel? existing,
    String? prefillTitle,
    String? prefillCategory,
    double? prefillWeightKg,
    String? prefillScanId,
  }) async {
    final isEdit = existing != null;
    final formKey = GlobalKey<FormState>();
    final titleCtrl = TextEditingController(
      text: existing?.title ?? prefillTitle ?? '',
    );
    final weightCtrl = TextEditingController(
      text: existing != null
          ? existing.estimatedWeightKg.toString()
          : (prefillWeightKg != null ? prefillWeightKg.toString() : ''),
    );
    final slotCtrl = TextEditingController(
      text: existing?.preferredTimeSlot ?? 'Morning 9 AM - 12 PM',
    );
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    String selectedCategory = isEdit
        ? _resolvePrefillCategory(existing.category)
        : _resolvePrefillCategory(prefillCategory);
    String selectedCondition =
        isEdit && _conditions.contains(existing.condition)
        ? existing.condition
        : _conditions.first;
    bool submitting = false;
    String? sheetError;
    PickedWasteImage? attachedPhoto;
    LocationSelectionResult? selectedLocation =
        (existing?.latitude != null && existing?.longitude != null)
        ? LocationSelectionResult(
            label: existing?.area ?? existing?.city ?? 'Existing Location',
            addressLine: existing?.addressLine,
            area: existing?.area,
            city: existing?.city,
            latitude: existing!.latitude!,
            longitude: existing.longitude!,
          )
        : null;
    final cityCtrl = TextEditingController(
      text: existing?.city ?? AuthService.instance.currentUser?.city ?? '',
    );
    final areaCtrl = TextEditingController(
      text: existing?.area ?? AuthService.instance.currentUser?.area ?? '',
    );
    final addressCtrl = TextEditingController(text: existing?.addressLine ?? '');

    final saved = await showModalBottomSheet<WasteListingModel>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> pickListingPhoto() async {
              try {
                final picker =
                    widget.imagePickerService ?? WasteImagePickerService();
                final picked = await picker.pickFromGallery();
                if (picked != null) {
                  setSheetState(() {
                    attachedPhoto = picked;
                    sheetError = null;
                  });
                }
              } on WasteImageValidationException catch (e) {
                setSheetState(() => sheetError = e.message);
              }
            }

            Future<void> submitWithStatus(String targetStatus) async {
              if (submitting || !formKey.currentState!.validate()) return;
              setSheetState(() {
                submitting = true;
                sheetError = null;
              });
              try {
                WasteListingModel item;
                if (isEdit) {
                  item = await _service.updateListing(
                    listingId: existing.id,
                    title: titleCtrl.text.trim(),
                    category: selectedCategory,
                    estimatedWeightKg: double.parse(weightCtrl.text.trim()),
                    condition: selectedCondition,
                    preferredTimeSlot: slotCtrl.text.trim(),
                    description: descCtrl.text.trim(),
                    city: cityCtrl.text.trim(),
                    area: areaCtrl.text.trim(),
                    addressLine: addressCtrl.text.trim(),
                    savedLocationId: selectedLocation?.savedLocationId,
                    latitude: selectedLocation?.savedLocationId == null
                        ? selectedLocation?.latitude
                        : null,
                    longitude: selectedLocation?.savedLocationId == null
                        ? selectedLocation?.longitude
                        : null,
                    status: targetStatus,
                  );
                } else {
                  item = await _service.createListing(
                    title: titleCtrl.text.trim(),
                    category: selectedCategory,
                    estimatedWeightKg: double.parse(weightCtrl.text.trim()),
                    condition: selectedCondition,
                    preferredTimeSlot: slotCtrl.text.trim(),
                    description: descCtrl.text.trim(),
                    city: cityCtrl.text.trim(),
                    area: areaCtrl.text.trim(),
                    addressLine: addressCtrl.text.trim(),
                    savedLocationId: selectedLocation?.savedLocationId,
                    latitude: selectedLocation?.savedLocationId == null
                        ? selectedLocation?.latitude
                        : null,
                    longitude: selectedLocation?.savedLocationId == null
                        ? selectedLocation?.longitude
                        : null,
                    status: targetStatus,
                    aiScanId: prefillScanId,
                  );
                }
                if (attachedPhoto != null) {
                  item = await _service.uploadListingImage(
                    listingId: item.id,
                    imageBytes: attachedPhoto!.bytes,
                    fileName: attachedPhoto!.fileName,
                  );
                }
                if (!ctx.mounted) return;
                Navigator.of(ctx).pop(item);
              } on ListingException catch (e) {
                setSheetState(() {
                  sheetError = e.message;
                  submitting = false;
                });
              }
            }

            return ResponsiveBottomSheet(
              disposeOnUnmount: [
                titleCtrl,
                weightCtrl,
                slotCtrl,
                descCtrl,
                cityCtrl,
                areaCtrl,
                addressCtrl,
              ],
              child: Form(
                key: formKey,
                child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isEdit
                              ? 'Edit Scrap Listing'
                              : 'Post Recyclable Scrap Listing',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                      if (prefillScanId != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Linked to verified AI Scan ($prefillScanId)',
                          style: Theme.of(ctx).textTheme.bodySmall
                              ?.copyWith(color: AppColors.primary),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (sheetError != null) ...[
                        Text(
                          sheetError!,
                          style: const TextStyle(color: AppColors.error),
                        ),
                        const SizedBox(height: 8),
                      ],
                      TextFormField(
                        controller: titleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Listing Title',
                          hintText: 'e.g. Clean PET Bottles & Cartons',
                        ),
                        validator: (val) =>
                            (val == null || val.trim().length < 3)
                            ? 'Enter at least 3 characters'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: selectedCategory,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                        ),
                        items: _categories
                            .map(
                              (c) => DropdownMenuItem(value: c, child: Text(c)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null)
                            setSheetState(() => selectedCategory = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      AdaptiveFormPair(
                        gap: 12,
                        splitMinWidth: 420,
                        first: TextFormField(
                          controller: weightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Est. Weight (kg)',
                            hintText: '5.0',
                          ),
                          validator: (val) {
                            final parsed = double.tryParse(val?.trim() ?? '');
                            if (parsed == null || parsed <= 0) {
                              return 'Enter weight > 0';
                            }
                            return null;
                          },
                        ),
                        second: DropdownButtonFormField<String>(
                          initialValue: selectedCondition,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Condition',
                          ),
                          items: _conditions
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(
                                    c[0].toUpperCase() + c.substring(1),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setSheetState(() => selectedCondition = v);
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: slotCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Preferred Pickup Window',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: descCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      AdaptiveFormPair(
                        gap: 10,
                        splitMinWidth: 420,
                        first: TextFormField(
                          controller: areaCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Area (optional)',
                          ),
                        ),
                        second: TextFormField(
                          controller: cityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'City (optional)',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: addressCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Pickup Address (optional, private)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: submitting
                            ? null
                            : () async {
                                final res = await LocationPickerSheet.show(
                                  ctx,
                                  initialLatitude: selectedLocation?.latitude,
                                  initialLongitude: selectedLocation?.longitude,
                                  initialAddressLine: addressCtrl.text.trim(),
                                  initialArea: areaCtrl.text.trim(),
                                  initialCity: cityCtrl.text.trim(),
                                  title: 'Select Pickup Location',
                                );
                                if (res == null) return;
                                setSheetState(() {
                                  selectedLocation = res;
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
                        icon: const Icon(Icons.map_outlined, size: 18),
                        label: Text(
                          selectedLocation == null
                              ? 'Pick on KabadiMap / Saved Location'
                              : 'Location Set: ${selectedLocation!.label} (${selectedLocation!.latitude.toStringAsFixed(4)}, ${selectedLocation!.longitude.toStringAsFixed(4)})',
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: submitting ? null : pickListingPhoto,
                        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                        label: Text(
                          attachedPhoto != null
                              ? 'Photo Ready: ${attachedPhoto!.fileName}'
                              : ((existing?.imageUrl != null)
                                    ? 'Replace Waste Photo'
                                    : 'Attach Waste Photo (optional)'),
                        ),
                      ),
                      if (attachedPhoto != null) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppConstants.radiusSm,
                          ),
                          child: Image.memory(
                            attachedPhoto!.bytes,
                            height: 100,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: submitting
                                  ? null
                                  : () => submitWithStatus('draft'),
                              child: const Text('Save Draft'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: submitting
                                  ? null
                                  : () => submitWithStatus('open'),
                              child: Text(
                                submitting
                                    ? 'Saving...'
                                    : (isEdit ? 'Save & Publish' : 'Publish'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
          },
        );
      },
    );

    if (saved != null && mounted) {
      final savedItem = saved;
      setState(() {
        if (isEdit) {
          _listings = _listings
              .map((e) => e.id == savedItem.id ? savedItem : e)
              .toList();
        } else {
          _listings = [savedItem, ..._listings];
          if (savedItem.status == ListingStatus.open) {
            _recentlyCreatedListing = savedItem;
          }
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedItem.status == ListingStatus.draft
                ? 'Listing saved as draft.'
                : 'Waste listing published.',
          ),
        ),
      );
    }
  }

  Future<void> _setListingStatus(WasteListingModel item, String target) async {
    try {
      final updated = await _service.updateListing(
        listingId: item.id,
        status: target,
      );
      if (!mounted) return;
      setState(() {
        _listings = _listings
            .map((e) => e.id == updated.id ? updated : e)
            .toList();
      });
    } on ListingException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _cancelListing(WasteListingModel item) async {
    try {
      final updated = await _service.cancelListing(item.id);
      if (!mounted) return;
      setState(() {
        _listings = _listings
            .map((e) => e.id == updated.id ? updated : e)
            .toList();
      });
    } on ListingException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _requestPickupForListing(WasteListingModel item) async {
    if (_requestingPickupIds.contains(item.id) ||
        _activePickupListingIds.contains(item.id)) {
      return;
    }
    setState(() => _requestingPickupIds.add(item.id));
    try {
      await _ecosystem.requestPickup(
        listingId: item.id,
        scheduledWindow: item.preferredTimeSlot,
      );
      if (!mounted) return;
      setState(() {
        _activePickupListingIds = {..._activePickupListingIds, item.id};
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Pickup requested for this listing.'),
          action: SnackBarAction(
            label: 'Track',
            onPressed: () {
              Navigator.of(context)
                  .push(PageTransitions.slideFadeRoute(const PickupsScreen()));
            },
          ),
        ),
      );
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) {
        setState(() => _requestingPickupIds.remove(item.id));
      }
    }
  }

  Widget _buildPostCreateNextStepsBanner(WasteListingModel item) {
    final hasPickup = _activePickupListingIds.contains(item.id);
    final isRequesting = _requestingPickupIds.contains(item.id);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.secondaryLight.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Listing Published: ${item.title}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: AppTypography.of(context).cardHeading,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Dismiss',
                onPressed: () => setState(() => _recentlyCreatedListing = null),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Choose your next household recycling action:',
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hasPickup)
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: () => Navigator.of(
                    context,
                  ).push(PageTransitions.slideFadeRoute(const PickupsScreen())),
                  icon: const Icon(Icons.local_shipping_outlined, size: 16),
                  label: const Text('View Pickup Status'),
                )
              else
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: isRequesting
                      ? null
                      : () => _requestPickupForListing(item),
                  icon: const Icon(Icons.local_shipping_outlined, size: 16),
                  label: Text(
                    isRequesting ? 'Requesting...' : 'Request Pickup Now',
                  ),
                ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => Navigator.of(context).push(
                  PageTransitions.slideFadeRoute(
                    ScrapDnaScreen(
                      initialSourceType: 'listing',
                      initialSourceId: item.id,
                    ),
                  ),
                ),
                icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                label: const Text('ScrapDNA Passport'),
              ),
              if (Navigator.of(context).canPop())
                TextButton.icon(
                  onPressed: () =>
                      Navigator.of(context).popUntil((route) => route.isFirst),
                  icon: const Icon(Icons.home_outlined, size: 16),
                  label: const Text('Back to Dashboard'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isAuthenticated = AuthService.instance.isAuthenticated;
    final canCreate =
        user != null &&
        (user.role == UserRole.household || user.role == UserRole.admin);

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Waste Listings'),
        actions: [
          if (isAuthenticated && user?.role == UserRole.kabadiwala)
            TextButton.icon(
              onPressed: _openMyOffersSheet,
              icon: const Icon(Icons.local_offer_outlined, size: 18),
              label: const Text('My Offers'),
            ),
          if (Navigator.of(context).canPop())
            IconButton(
              icon: const Icon(Icons.home_outlined),
              tooltip: 'Back to Dashboard',
              onPressed: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          if (isAuthenticated)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _isLoading ? null : _loadListings,
              tooltip: 'Refresh Listings',
            ),
        ],
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () => _openListingEditorSheet(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Post Scrap'),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            )
          : null,
      body: SafeArea(
        child: !isAuthenticated
            ? _buildUnauthenticatedState(context)
            : _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? _buildErrorState(context)
            : _listings.isEmpty
            ? _buildEmptyState(context, canCreate: canCreate)
            : ResponsivePageContainer(
                desktopMaxWidth: 1320,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    if (_duplicateScanNotice != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warningContainer,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              color: AppColors.warning,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _duplicateScanNotice!,
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).secondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_recentlyCreatedListing != null) ...[
                      const SizedBox(height: 10),
                      _buildPostCreateNextStepsBanner(_recentlyCreatedListing!),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: const InputDecoration(
                                hintText:
                                    'Search by material, city, area, or title...',
                                prefixIcon: Icon(Icons.search_rounded),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilterChip(
                            avatar: const Icon(Icons.map_outlined, size: 16),
                            label: const Text('Map View'),
                            selected: _showMap,
                            onSelected: (v) => setState(() => _showMap = v),
                          ),
                          const SizedBox(width: 6),
                          FilterChip(
                            avatar: const Icon(Icons.near_me_outlined, size: 16),
                            label: const Text('Nearest'),
                            selected: _sortByDistance,
                            onSelected: (v) {
                              setState(() => _sortByDistance = v);
                              _loadListings();
                            },
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 52,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: const Text('Open Only'),
                              selected: _openOnly,
                              onSelected: (v) => setState(() => _openOnly = v),
                            ),
                          ),
                          ...['All', ..._categories].map(
                            (cat) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(cat),
                                selected: _selectedCategory == cat,
                                onSelected: (_) =>
                                    setState(() => _selectedCategory = cat),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _filteredListings.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'No listings match current filters.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    style: AdaptiveButtonStyles.inlineOutlined,
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {
                                        _openOnly = false;
                                        _selectedCategory = 'All';
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.filter_alt_off_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Clear Filters'),
                                  ),
                                ],
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _loadListings,
                              child: ListView(
                                padding: const EdgeInsets.fromLTRB(
                                  0,
                                  AppConstants.spacingMd,
                                  0,
                                  AppConstants.floatingOverlayBottomClearance,
                                ),
                                children: [
                                  if (_showMap) ...[
                                    KabadiMapView(
                                      height:
                                          ScreenSize.of(context) ==
                                              ScreenSize.desktop
                                          ? 340
                                          : 250,
                                      markers: _filteredListings
                                          .map(
                                            (e) => e.toMapMarkerData(
                                              roleTag: 'listing',
                                            ),
                                          )
                                          .toList(),
                                      selectedMarkerId: _selectedMapListingId,
                                      onMarkerTap: (m) => setState(
                                        () => _selectedMapListingId = m.id,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],
                                  ResponsiveGrid(
                                    mobileColumns: 1,
                                    tabletColumns: 2,
                                    desktopColumns: 2,
                                    children: _filteredListings
                                        .asMap()
                                        .entries
                                        .map(
                                          (entry) => FadeSlideEntrance(
                                            delay: Duration(
                                              milliseconds:
                                                  (entry.key < 6
                                                      ? entry.key
                                                      : 5) *
                                                  35,
                                            ),
                                            child: _buildListingCard(
                                              context,
                                              entry.value,
                                              currentUser: user,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
      ),
      ),
    );
  }

  Widget _buildUnauthenticatedState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              size: 48,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              'Sign In Required',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Sign in with a Household, Kabadiwala, or Recycler account to view and manage live scrap listings.',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).pushReplacement(
                  PageTransitions.fadeRoute(const LoginScreen()),
                );
              },
              icon: const Icon(Icons.login_rounded),
              label: const Text('Go to Sign In'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: AppColors.error,
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Unable to load listings.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: _loadListings,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, {required bool canCreate}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.recycling_outlined,
              size: 52,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              'No Waste Listings Yet',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              canCreate
                  ? 'Tap "Post Scrap" to create a real recyclable scrap listing for nearby Kabadiwalas.'
                  : 'No open household waste listings are currently available in the database.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSubmitOfferDialog(WasteListingModel item) async {
    final rateCtrl = TextEditingController();
    final windowCtrl = TextEditingController(
      text: item.preferredTimeSlot ?? '',
    );
    final msgCtrl = TextEditingController();
    final submission = await showDialog<({String rate, String window, String msg})>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Make Offer • ${item.title}',
        disposeOnUnmount: [rateCtrl, windowCtrl, msgCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: rateCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Offered Rate (INR/kg)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: windowCtrl,
              decoration: const InputDecoration(
                labelText: 'Proposed Pickup Window',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: msgCtrl,
              decoration: const InputDecoration(
                labelText: 'Note for Household (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop((
              rate: rateCtrl.text.trim(),
              window: windowCtrl.text.trim(),
              msg: msgCtrl.text.trim(),
            )),
            child: const Text('Submit Offer'),
          ),
        ],
      ),
    );

    if (submission == null || !mounted) return;
    final rate = double.tryParse(submission.rate);
    if (rate == null || rate <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid positive rate per kg.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    try {
      final offer = await EcosystemService.instance.submitOffer(
        listingId: item.id,
        offeredRatePerKg: rate,
        proposedPickupWindow: submission.window,
        message: submission.msg,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Offer submitted (Est. INR ${offer.estimatedTotalInr.toStringAsFixed(2)}).',
          ),
        ),
      );
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _openMyOffersSheet() async {
    List<PickupOfferModel> offers = [];
    String? errorMsg;
    try {
      offers = await EcosystemService.instance.fetchOffers();
    } on EcosystemException catch (e) {
      errorMsg = e.message;
    }
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'My Submitted Offers',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (errorMsg != null)
                  Text(errorMsg, style: const TextStyle(color: AppColors.error))
                else if (offers.isEmpty)
                  const Text('You have not submitted any listing offers yet.')
                else
                  ...offers.map(
                    (offer) => Card(
                      child: ListTile(
                        title: Text(
                          '${offer.listingTitle ?? offer.listingId} • INR ${offer.offeredRatePerKg.toStringAsFixed(2)}/kg',
                        ),
                        subtitle: Text(
                          'Est. INR ${offer.estimatedTotalInr.toStringAsFixed(2)} • Status: ${offer.status}',
                        ),
                        trailing: offer.status == 'pending'
                            ? TextButton(
                                onPressed: () async {
                                  try {
                                    final updated = await EcosystemService
                                        .instance
                                        .withdrawOffer(offer.id);
                                    setSheetState(() {
                                      offers = offers
                                          .map(
                                            (o) => o.id == updated.id
                                                ? updated
                                                : o,
                                          )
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
                                child: const Text(
                                  'Withdraw',
                                  style: TextStyle(color: AppColors.error),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openViewOffersSheet(WasteListingModel item) async {
    List<PickupOfferModel> offers = [];
    String? errorMsg;
    try {
      offers = await EcosystemService.instance.fetchOffers(listingId: item.id);
    } on EcosystemException catch (e) {
      errorMsg = e.message;
    }
    if (!mounted) return;

    String? busyOfferId;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Kabadiwala Offers • ${item.title}',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  if (errorMsg != null)
                    Text(
                      errorMsg,
                      style: const TextStyle(color: AppColors.error),
                    )
                  else if (offers.isEmpty)
                    const Text('No offers received for this listing yet.')
                  else
                    ...offers.map(
                      (offer) => Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'INR ${offer.offeredRatePerKg.toStringAsFixed(2)}/kg • Est. INR ${offer.estimatedTotalInr.toStringAsFixed(2)}',
                                style: Theme.of(ctx).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${offer.kabadiwalaName ?? 'Kabadiwala'} • ${offer.status}',
                              ),
                              if (offer.status == 'pending') ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton(
                                      onPressed: busyOfferId != null
                                          ? null
                                          : () async {
                                              setSheetState(
                                                () => busyOfferId = offer.id,
                                              );
                                              try {
                                                await EcosystemService.instance
                                                    .rejectOffer(offer.id);
                                                if (!ctx.mounted) return;
                                                Navigator.of(ctx).pop();
                                                if (mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Offer rejected.',
                                                          ),
                                                        ),
                                                      );
                                                }
                                              } on EcosystemException catch (
                                                e
                                              ) {
                                                if (ctx.mounted) {
                                                  setSheetState(
                                                    () => busyOfferId = null,
                                                  );
                                                }
                                                if (mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      content: Text(e.message),
                                                      backgroundColor:
                                                          AppColors.error,
                                                    ),
                                                  );
                                                }
                                              }
                                            },
                                      child: const Text('Reject'),
                                    ),
                                    ElevatedButton(
                                      style: AdaptiveButtonStyles.inlinePrimary,
                                      onPressed: busyOfferId != null
                                          ? null
                                          : () async {
                                              setSheetState(
                                                () => busyOfferId = offer.id,
                                              );
                                              try {
                                                await EcosystemService.instance
                                                    .acceptOffer(offer.id);
                                                if (!ctx.mounted) return;
                                                Navigator.of(ctx).pop();
                                                await _loadListings();
                                                if (mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Offer accepted! Pickup assigned.',
                                                          ),
                                                        ),
                                                      );
                                                }
                                              } on EcosystemException catch (
                                                e
                                              ) {
                                                if (ctx.mounted) {
                                                  setSheetState(
                                                    () => busyOfferId = null,
                                                  );
                                                }
                                                if (mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      content: Text(e.message),
                                                      backgroundColor:
                                                          AppColors.error,
                                                    ),
                                                  );
                                                }
                                              }
                                            },
                                      child: Text(
                                        busyOfferId == offer.id
                                            ? 'Accepting...'
                                            : 'Accept',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openMatchRecyclersSheet(WasteListingModel item) async {
    MatchingResultModel? result;
    String? err;
    try {
      result = await EcosystemService.instance.matchRecyclersForListing(
        item.id,
      );
    } on EcosystemException catch (e) {
      err = e.message;
    }
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Matched Verified Recyclers • ${item.category}',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              if (result != null) ...[
                const SizedBox(height: 6),
                Text(
                  result.distanceNote,
                  style: Theme.of(ctx).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
              const SizedBox(height: 12),
              if (err != null)
                Text(err, style: const TextStyle(color: AppColors.error))
              else if (result == null || result.matches.isEmpty)
                const Text(
                  'No verified recyclers currently match this listing material and criteria.',
                )
              else
                ...result.matches.map(
                  (m) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m.facilityName,
                                  style: Theme.of(ctx).textTheme.titleSmall,
                                ),
                              ),
                              Chip(
                                label: Text('Score ${m.suitabilityScore}/100'),
                                backgroundColor: AppColors.secondaryLight,
                              ),
                            ],
                          ),
                          if (m.area != null || m.city != null)
                            Text(
                              [m.area, m.city]
                                  .where((s) => s != null && s.isNotEmpty)
                                  .join(', '),
                            ),
                          if (m.distanceKm != null)
                            Text(
                              '${m.distanceKm!.toStringAsFixed(1)} km away',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          const SizedBox(height: 4),
                          ...m.matchReasons.map(
                            (reason) => Text(
                              '• $reason',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListingCard(
    BuildContext context,
    WasteListingModel item, {
    UserModel? currentUser,
  }) {
    final userId = currentUser?.id;
    final isOwner = userId != null && item.householdId == userId;
    final isKabadiwala = currentUser?.role == UserRole.kabadiwala;
    return Container(
      padding: const EdgeInsets.all(AppConstants.spacingMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Chip(
                label: Text(item.status.displayLabel),
                backgroundColor: item.status == ListingStatus.cancelled
                    ? AppColors.errorContainer
                    : AppColors.secondaryLight,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                '${item.category} • ${item.estimatedWeightKg.toStringAsFixed(1)} kg',
              ),
              Text('Condition: ${item.condition}'),
              if (item.area != null || item.city != null)
                Text(
                  [
                    item.area,
                    item.city,
                  ].where((s) => s != null && s.isNotEmpty).join(', '),
                ),
              if (item.distanceKm != null)
                Text(
                  '${item.distanceKm!.toStringAsFixed(1)} km away',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
          if (item.locationPrecision == 'approximate_area') ...[
            const SizedBox(height: 6),
            Chip(
              avatar: const Icon(Icons.radar_rounded, size: 15),
              label: const Text('Approximate pickup area'),
              backgroundColor: AppColors.warningContainer,
            ),
          ] else if (item.locationPrecision == 'exact') ...[
            const SizedBox(height: 6),
            Text(
              item.addressLine != null && item.addressLine!.isNotEmpty
                  ? 'Exact pickup: ${item.addressLine}'
                  : 'Exact map coordinates set',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.primaryDark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (item.preferredTimeSlot != null &&
              item.preferredTimeSlot!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Preferred window: ${item.preferredTimeSlot}',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (item.imageUrl != null && item.imageUrl!.isNotEmpty) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppConstants.radiusSm),
              child: Image.network(
                '${_service.baseUrl}${item.imageUrl}',
                height: 120,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Row(
                  children: [
                    Icon(
                      Icons.image_outlined,
                      size: 16,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 6),
                    Text('Waste photo attached'),
                  ],
                ),
              ),
            ),
          ],
          if (isKabadiwala && item.status == ListingStatus.open) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                onPressed: () => _openSubmitOfferDialog(item),
                icon: const Icon(Icons.local_offer_outlined, size: 18),
                label: const Text('Make Offer'),
              ),
            ),
          ],
          if (isOwner && item.status.isEditable) ...[
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _openListingEditorSheet(existing: item),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
                if (item.status == ListingStatus.draft)
                  ElevatedButton.icon(
                    onPressed: () => _setListingStatus(item, 'open'),
                    icon: const Icon(Icons.publish_outlined, size: 18),
                    label: const Text('Publish'),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => _setListingStatus(item, 'draft'),
                    icon: const Icon(Icons.unpublished_outlined, size: 18),
                    label: const Text('Unpublish'),
                  ),
                if (item.status == ListingStatus.open)
                  OutlinedButton.icon(
                    onPressed: () => _openMatchRecyclersSheet(item),
                    icon: const Icon(Icons.hub_outlined, size: 18),
                    label: const Text('Match Recyclers'),
                  ),
                if (item.status == ListingStatus.open)
                  OutlinedButton.icon(
                    onPressed: () => _openViewOffersSheet(item),
                    icon: const Icon(Icons.local_offer_outlined, size: 18),
                    label: const Text('View Offers'),
                  ),
                if (item.status == ListingStatus.open &&
                    _activePickupListingIds.contains(item.id))
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      PageTransitions.slideFadeRoute(const PickupsScreen()),
                    ),
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: const Text('Track Pickup'),
                  )
                else if (item.status == ListingStatus.open)
                  ElevatedButton.icon(
                    onPressed: _requestingPickupIds.contains(item.id)
                        ? null
                        : () => _requestPickupForListing(item),
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: Text(
                      _requestingPickupIds.contains(item.id)
                          ? 'Requesting...'
                          : 'Request Pickup',
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    PageTransitions.slideFadeRoute(
                      ScrapDnaScreen(
                        initialSourceType: 'listing',
                        initialSourceId: item.id,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: const Text('ScrapDNA'),
                ),
                if (item.status == ListingStatus.open)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      PageTransitions.slideFadeRoute(
                        AuctionsScreen(prefillListingId: item.id),
                      ),
                    ),
                    icon: const Icon(Icons.gavel_rounded, size: 18),
                    label: const Text('Auction Lot'),
                  ),
                TextButton.icon(
                  onPressed: () => _cancelListing(item),
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text('Cancel Listing'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
