import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/auction_models.dart';
import '../../models/ecosystem_models.dart';
import '../../models/payment_receipt_models.dart';
import '../../models/user_model.dart';
import '../../services/auction_service.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/payment_service.dart';
import '../../widgets/payments/payment_settlement_dialog.dart';
import '../../widgets/payments/payment_status_badge.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../recyclers/recyclers_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';

/// Role-aware Scrap Auctions Marketplace supporting Household->Collector and Collector->Recycler Sealed Auctions.
class AuctionsScreen extends StatefulWidget {
  final String? prefillListingId;
  final String? prefillInventoryId;
  final bool openCreateAuction;

  const AuctionsScreen({
    super.key,
    this.prefillListingId,
    this.prefillInventoryId,
    this.openCreateAuction = false,
  });

  @override
  State<AuctionsScreen> createState() => _AuctionsScreenState();
}

class _AuctionsScreenState extends State<AuctionsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _isLoading = false;
  bool _isLoadingDetail = false;
  String? _error;

  List<ScrapAuctionModel> _marketplaceAuctions = [];
  List<ScrapAuctionModel> _myAuctions = [];
  MyAwardsSummaryModel? _awardsSummary;
  ScrapAuctionModel? _selectedDetail;
  List<PaymentOrderModel> _awardPaymentOrders = [];
  RecyclerProfileModel? _myRecyclerProfile;

  // Marketplace Filters
  String _filterMaterial = '';
  String _filterKind = '';
  String _filterStatus = '';
  final TextEditingController _filterCityCtrl = TextEditingController();
  final TextEditingController _filterMinQtyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (AuthService.instance.isAuthenticated) {
      _loadAll().then((_) {
        if (!mounted) return;
        if (widget.prefillListingId != null ||
            widget.prefillInventoryId != null ||
            widget.openCreateAuction) {
          _openCreateAuctionDialog(
            prefillListingId: widget.prefillListingId,
            prefillInventoryId: widget.prefillInventoryId,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _filterCityCtrl.dispose();
    _filterMinQtyCtrl.dispose();
    super.dispose();
  }

  UserModel? get _currentUser => AuthService.instance.currentUser;
  bool get _canCreateAuction {
    final role = _currentUser?.role;
    return role == UserRole.household ||
        role == UserRole.kabadiwala ||
        role == UserRole.admin;
  }

  bool get _isRecycler => _currentUser?.role == UserRole.recycler;
  bool get _isCollector => _currentUser?.role == UserRole.kabadiwala;

  bool _canBidOnAuction(ScrapAuctionModel a) {
    if (a.status != 'open') return false;
    final user = _currentUser;
    if (user == null || a.sellerUserId == user.id) return false;
    if (a.isHouseholdOrigin) {
      return user.role == UserRole.kabadiwala;
    }
    return user.role == UserRole.recycler &&
        (_myRecyclerProfile?.isVerified == true);
  }

  Future<void> _loadAll({String? keepSelectedId}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        AuctionService.instance.fetchAuctions(
          materialCategory: _filterMaterial.isEmpty ? null : _filterMaterial,
          auctionKind: _filterKind.isEmpty ? null : _filterKind,
          status: _filterStatus.isEmpty ? null : _filterStatus,
          city: _filterCityCtrl.text.trim().isEmpty
              ? null
              : _filterCityCtrl.text.trim(),
          minQuantity: _filterMinQtyCtrl.text.trim().isEmpty
              ? null
              : _filterMinQtyCtrl.text.trim(),
        ),
        AuctionService.instance.fetchAuctions(mineOnly: true),
        AuctionService.instance.fetchMyAwards(),
        PaymentService.instance
            .listMyOrders(settlementType: 'auction_award')
            .catchError((_) => <PaymentOrderModel>[]),
        if (_isRecycler)
          EcosystemService.instance
              .fetchMyRecyclerProfile()
              .catchError((_) => null)
        else
          Future<RecyclerProfileModel?>.value(null),
      ]);

      final market = results[0] as List<ScrapAuctionModel>;
      final mine = results[1] as List<ScrapAuctionModel>;
      final awards = results[2] as MyAwardsSummaryModel;
      final payOrders = results[3] as List<PaymentOrderModel>;
      final recProfile = results[4] as RecyclerProfileModel?;

      ScrapAuctionModel? detail;
      final targetId =
          keepSelectedId ??
          _selectedDetail?.id ??
          (market.isNotEmpty
              ? market.first.id
              : (mine.isNotEmpty ? mine.first.id : null));
      if (targetId != null) {
        try {
          detail = await AuctionService.instance.fetchAuctionDetail(targetId);
        } catch (_) {
          detail = null;
        }
      }

      if (!mounted) return;
      setState(() {
        _marketplaceAuctions = market;
        _myAuctions = mine;
        _awardsSummary = awards;
        _awardPaymentOrders = payOrders;
        _myRecyclerProfile = recProfile;
        _selectedDetail = detail;
        _isLoading = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _selectAuction(
    ScrapAuctionModel auction, {
    bool openSheetOnNarrow = false,
  }) async {
    setState(() => _isLoadingDetail = true);
    try {
      final detail = await AuctionService.instance.fetchAuctionDetail(
        auction.id,
      );
      if (!mounted) return;
      setState(() {
        _selectedDetail = detail;
        _isLoadingDetail = false;
      });
      if (openSheetOnNarrow) {
        _showMobileDetailSheet(detail);
      }
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingDetail = false);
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

  Future<void> _openCreateAuctionDialog({
    String? prefillListingId,
    String? prefillInventoryId,
  }) async {
    AuctionEligibleSourcesModel sources;
    try {
      sources = await AuctionService.instance.fetchEligibleSources();
    } on EcosystemException catch (e) {
      _showSnack(e.message, isError: true);
      return;
    }
    if (!mounted) return;

    final isHousehold = _currentUser?.role == UserRole.household;
    String auctionKind = 'individual';
    String sourceMode;
    if (isHousehold) {
      sourceMode =
          sources.listings.isNotEmpty ? 'listing' : 'standalone';
    } else if (prefillInventoryId != null &&
        sources.inventoryItems.any((i) => i.id == prefillInventoryId)) {
      sourceMode = 'inventory';
    } else if (sources.inventoryItems.isNotEmpty) {
      sourceMode = 'inventory';
    } else if (sources.completedPools.isNotEmpty &&
        _currentUser?.role == UserRole.kabadiwala) {
      sourceMode = 'pool';
    } else {
      sourceMode = 'standalone';
    }
    if (sourceMode == 'pool') auctionKind = 'collective';

    String? selectedListingId = prefillListingId != null &&
            sources.listings.any((l) => l.id == prefillListingId)
        ? prefillListingId
        : (sources.listings.isNotEmpty ? sources.listings.first.id : null);
    String? selectedInvId = prefillInventoryId != null &&
            sources.inventoryItems.any((i) => i.id == prefillInventoryId)
        ? prefillInventoryId
        : (sources.inventoryItems.isNotEmpty
            ? sources.inventoryItems.first.id
            : null);
    String? selectedPoolId = sources.completedPools.isNotEmpty
        ? sources.completedPools.first.id
        : null;

    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String materialCat = 'plastic';
    String quality = 'clean';
    final initialQty = selectedInvId != null
        ? sources.inventoryItems
            .firstWhere((i) => i.id == selectedInvId)
            .availableQuantity
        : '25.000';
    final qtyCtrl = TextEditingController(text: initialQty);
    String unit = 'kg';
    final reserveCtrl = TextEditingController(text: '500.00');
    final cityCtrl = TextEditingController(
      text: _currentUser?.city ?? 'Pune',
    );
    final allowedCitiesCtrl = TextEditingController();
    final durationHoursCtrl = TextEditingController(text: '24');
    bool allowRevision = true;
    bool authorizationConfirmed = true;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return ResponsiveDialog(
              title: isHousehold
                  ? 'Auction Household Scrap to Collectors'
                  : 'Sell to Verified Recyclers (Auction)',
              maxWidth: 540,
              disposeOnUnmount: [
                titleCtrl,
                descCtrl,
                qtyCtrl,
                reserveCtrl,
                cityCtrl,
                allowedCitiesCtrl,
                durationHoursCtrl,
              ],
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: auctionKind,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Auction Kind',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'individual',
                        child: Text('Individual Scrap Auction'),
                      ),
                      if (_currentUser?.role == UserRole.kabadiwala ||
                          _currentUser?.role == UserRole.admin)
                        const DropdownMenuItem(
                          value: 'collective',
                          child: Text('Collective Pool Auction'),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setDialogState(() {
                        auctionKind = v;
                        if (v == 'collective') {
                          sourceMode = 'pool';
                        } else if (sourceMode == 'pool') {
                          sourceMode = isHousehold
                              ? (sources.listings.isNotEmpty
                                  ? 'listing'
                                  : 'standalone')
                              : (sources.inventoryItems.isNotEmpty
                                  ? 'inventory'
                                  : 'standalone');
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  if (auctionKind == 'individual') ...[
                    DropdownButtonFormField<String>(
                      initialValue: sourceMode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Material Source',
                      ),
                      items: [
                        if (sources.listings.isNotEmpty)
                          const DropdownMenuItem(
                            value: 'listing',
                            child: Text('My Open Waste Listing'),
                          ),
                        if (!isHousehold && sources.inventoryItems.isNotEmpty)
                          const DropdownMenuItem(
                            value: 'inventory',
                            child: Text('Collector Inventory Lot'),
                          ),
                        const DropdownMenuItem(
                          value: 'standalone',
                          child: Text('Custom Scrap Lot'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setDialogState(() => sourceMode = v);
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (auctionKind == 'individual' &&
                      sourceMode == 'listing' &&
                      sources.listings.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      initialValue: selectedListingId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Open Waste Listing',
                      ),
                      items: sources.listings
                          .map(
                            (l) => DropdownMenuItem(
                              value: l.id,
                              child: Text(
                                '${l.title} (${l.estimatedWeightKg} kg ${l.category})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => selectedListingId = v),
                    ),
                    const SizedBox(height: 12),
                  ],
                      if (auctionKind == 'collective') ...[
                        if (sources.completedPools.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'No completed pools with 100% contributor approvals are currently available.',
                              style: TextStyle(
                                color: AppColors.error,
                                fontSize: AppTypography.of(ctx).secondary,
                              ),
                            ),
                          )
                        else
                          DropdownButtonFormField<String>(
                            initialValue: selectedPoolId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Approved Completed Scrap Pool',
                            ),
                            items: sources.completedPools
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p.id,
                                    child: Text(
                                      '${p.title} (${p.completedQuantity} ${p.unit} ${p.materialCategory})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setDialogState(() => selectedPoolId = v),
                          ),
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: authorizationConfirmed,
                          onChanged: (v) => setDialogState(
                            () => authorizationConfirmed = v ?? false,
                          ),
                          title: Text(
                            'Confirm collective group & contributor auction authorization',
                            style: TextStyle(
                              fontSize: AppTypography.of(ctx).secondary,
                            ),
                          ),
                        ),
                      ],
                      if (auctionKind == 'individual' &&
                          sourceMode == 'inventory') ...[
                        DropdownButtonFormField<String>(
                          initialValue: selectedInvId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Select Inventory Lot',
                          ),
                          items: sources.inventoryItems
                              .map(
                                (i) => DropdownMenuItem(
                                  value: i.id,
                                  child: Text(
                                    '${i.materialCategory.toUpperCase()} (${i.availableQuantity} ${i.unit} avail)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setDialogState(() => selectedInvId = v),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Quantity to Lock for Auction',
                          ),
                        ),
                      ],
                      if (auctionKind == 'individual' &&
                          sourceMode == 'standalone') ...[
                        TextField(
                          controller: titleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Auction Title',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: materialCat,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Material',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'plastic',
                                    child: Text('Plastic'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'paper',
                                    child: Text('Paper'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'metal',
                                    child: Text('Metal'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'glass',
                                    child: Text('Glass'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'e_waste',
                                    child: Text('E-Waste'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'organic',
                                    child: Text('Organic'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null)
                                    setDialogState(() => materialCat = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: quality,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Quality',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'clean',
                                    child: Text('Clean'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'mixed',
                                    child: Text('Mixed'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'graded',
                                    child: Text('Graded'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null)
                                    setDialogState(() => quality = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: qtyCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Quantity',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: unit,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Unit',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'kg',
                                    child: Text('kg'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'ton',
                                    child: Text('ton'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setDialogState(() => unit = v);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: reserveCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Reserve Price Total (₹)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: durationHoursCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Duration (Hours)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: cityCtrl,
                              decoration: const InputDecoration(
                                labelText: 'City',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: allowedCitiesCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Allowed Bidder Cities (optional)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: descCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Quality & Pickup Notes (optional)',
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: allowRevision,
                        onChanged: (v) =>
                            setDialogState(() => allowRevision = v),
                        title: Text(
                          'Allow bidders to revise sealed bids before close',
                          style: TextStyle(
                            fontSize: AppTypography.of(ctx).secondary,
                          ),
                        ),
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
                  onPressed: () async {
                    final hours =
                        int.tryParse(durationHoursCtrl.text.trim()) ?? 24;
                    final closesAt = DateTime.now()
                        .toUtc()
                        .add(Duration(hours: hours < 1 ? 1 : hours))
                        .toIso8601String();
                    final allowedCities = allowedCitiesCtrl.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList();

                    final payload = <String, dynamic>{
                      'auction_kind': auctionKind,
                      'reserve_price_total': reserveCtrl.text.trim(),
                      'city': cityCtrl.text.trim().isEmpty
                          ? null
                          : cityCtrl.text.trim(),
                      'allowed_cities': allowedCities,
                      'description': descCtrl.text.trim().isEmpty
                          ? null
                          : descCtrl.text.trim(),
                      'closes_at': closesAt,
                      'allow_bid_revision': allowRevision,
                      'authorization_confirmed': authorizationConfirmed,
                      'open_immediately': true,
                    };

                    if (auctionKind == 'collective') {
                      if (selectedPoolId == null) {
                        _showSnack(
                          'Select a completed scrap pool first.',
                          isError: true,
                        );
                        return;
                      }
                      payload['scrap_pool_id'] = selectedPoolId;
                    } else if (sourceMode == 'listing' &&
                        selectedListingId != null) {
                      payload['waste_listing_id'] = selectedListingId;
                    } else if (sourceMode == 'inventory' &&
                        selectedInvId != null) {
                      payload['collector_inventory_item_id'] = selectedInvId;
                      payload['quantity'] = qtyCtrl.text.trim();
                    } else {
                      payload['title'] = titleCtrl.text.trim().isEmpty
                          ? null
                          : titleCtrl.text.trim();
                      payload['material_category'] = materialCat;
                      payload['quality'] = quality;
                      payload['quantity'] = qtyCtrl.text.trim();
                      payload['unit'] = unit;
                    }

                    try {
                      final createdAuc = await AuctionService.instance
                          .createAuction(payload);
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                      await _loadAll(keepSelectedId: createdAuc.id);
                      _showSnack('Auction ${createdAuc.auctionCode} launched.');
                    } on EcosystemException catch (e) {
                      _showSnack(e.message, isError: true);
                    }
                  },
                  child: const Text('Launch Auction'),
                ),
              ],
            );
          },
        );
      },
    );

    if (created == true && mounted) {
      setState(() {});
    }
  }

  Future<void> _openSubmitBidDialog(ScrapAuctionModel auction) async {
    final amountCtrl = TextEditingController(
      text: auction.myBid?.bidAmountTotal ?? auction.reservePriceTotal,
    );
    final windowCtrl = TextEditingController(
      text: auction.myBid?.pickupWindow ?? '',
    );
    final condCtrl = TextEditingController(
      text: auction.myBid?.conditionsNote ?? '',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: auction.myBid == null
            ? 'Submit Confidential Sealed Bid'
            : 'Revise Sealed Bid',
        maxWidth: 460,
        disposeOnUnmount: [amountCtrl, windowCtrl, condCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${auction.title} • ${auction.quantity} ${auction.unit} • Reserve ₹${auction.reservePriceTotal}',
              style: TextStyle(
                fontSize: AppTypography.of(ctx).secondary,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Total Bid Amount (₹)',
                helperText: 'Sealed confidentially until auction closes.',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: windowCtrl,
              decoration: const InputDecoration(
                labelText: 'Proposed Pickup Window (optional)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: condCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Offer Conditions / Payment Terms (optional)',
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
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () async {
              try {
                await AuctionService.instance.submitOrReviseBid(
                  auctionId: auction.id,
                  bidAmountTotal: amountCtrl.text.trim(),
                  pickupWindow: windowCtrl.text.trim(),
                  conditionsNote: condCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadAll(keepSelectedId: auction.id);
                _showSnack('Sealed bid recorded confidentially.');
              } on EcosystemException catch (e) {
                _showSnack(e.message, isError: true);
              }
            },
            child: const Text('Submit Sealed Bid'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAwardDialog(
    ScrapAuctionModel auction,
    AuctionBidModel bid,
  ) async {
    final noteCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Confirm Winning Offer',
        maxWidth: 440,
        disposeOnUnmount: [noteCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Award ${auction.auctionCode} to ${bid.facilityName ?? bid.recyclerName ?? "Verified Recycler"} at ₹${bid.bidAmountTotal} (₹${bid.bidRatePerUnit}/${auction.unit})?',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Selection Rationale / Audit Note (optional)',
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
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () async {
              try {
                await AuctionService.instance.awardAuction(
                  auctionId: auction.id,
                  winningBidId: bid.id,
                  selectionNote: noteCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadAll(keepSelectedId: auction.id);
                _showSnack('Auction awarded to winning recycler.');
              } on EcosystemException catch (e) {
                _showSnack(e.message, isError: true);
              }
            },
            child: const Text('Confirm Award'),
          ),
        ],
      ),
    );
  }

  Future<void> _openRecordPaymentDialog(AuctionAwardModel award) async {
    final amtCtrl = TextEditingController(text: award.outstandingAmount);
    final refCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String channel = 'manual_upi';
    bool isVerifiedGateway = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ResponsiveDialog(
          title: 'Record Settlement Payment',
          maxWidth: 460,
          disposeOnUnmount: [amtCtrl, refCtrl, noteCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Payment Amount (₹)',
                  helperText:
                      'Remaining balance: ₹${award.outstandingAmount}',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: channel,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Payment Channel',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'manual_cash',
                    child: Text('Manual Cash Confirmation'),
                  ),
                  DropdownMenuItem(
                    value: 'manual_upi',
                    child: Text('Manual UPI Confirmation'),
                  ),
                  DropdownMenuItem(
                    value: 'manual_bank_transfer',
                    child: Text('Manual Bank Transfer'),
                  ),
                  DropdownMenuItem(
                    value: 'verified_gateway_reference',
                    child: Text('Verified Gateway Reference'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setDialogState(() {
                    channel = v;
                    isVerifiedGateway = v == 'verified_gateway_reference';
                  });
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Transaction / UTR Reference',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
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
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: () async {
                try {
                  await AuctionService.instance.recordSettlementPayment(
                    auctionId: award.auctionId,
                    amount: amtCtrl.text.trim(),
                    paymentChannel: channel,
                    referenceCode: refCtrl.text.trim(),
                    isVerifiedGateway: isVerifiedGateway,
                    notes: noteCtrl.text.trim(),
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadAll(keepSelectedId: award.auctionId);
                  _showSnack('Settlement payment recorded.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Confirm Receipt'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openConfirmPayoutDialog(
    AuctionContributorPayoutModel payout,
  ) async {
    final amtCtrl = TextEditingController(text: payout.outstandingAmount);
    final refCtrl = TextEditingController();
    String channel = 'manual_upi';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ResponsiveDialog(
          title: 'Confirm Contributor Payout',
          maxWidth: 440,
          disposeOnUnmount: [amtCtrl, refCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${payout.collectorName ?? payout.collectorUserId} • Share ${payout.sharePercentage}% (₹${payout.grossAllocatedAmount})',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Distribution Amount (₹)',
                  helperText:
                      'Remaining allocation: ₹${payout.outstandingAmount}',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: channel,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Channel'),
                items: const [
                  DropdownMenuItem(
                    value: 'manual_cash',
                    child: Text('Manual Cash'),
                  ),
                  DropdownMenuItem(
                    value: 'manual_upi',
                    child: Text('Manual UPI'),
                  ),
                  DropdownMenuItem(
                    value: 'manual_bank_transfer',
                    child: Text('Bank Transfer'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => channel = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Payout Reference (optional)',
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
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: () async {
                try {
                  await AuctionService.instance.confirmContributorPayout(
                    auctionId: payout.auctionId,
                    payoutId: payout.id,
                    amount: amtCtrl.text.trim(),
                    paymentChannel: channel,
                    payoutReference: refCtrl.text.trim(),
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadAll(keepSelectedId: payout.auctionId);
                  _showSnack('Contributor payout distribution confirmed.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Confirm Paid'),
            ),
          ],
        ),
      ),
    );
  }

  void _showMobileDetailSheet(ScrapAuctionModel detail) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => ResponsiveBottomSheet(
        child: _buildDetailInspector(detail),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'open':
      case 'ready_for_distribution':
        return AppColors.primary;
      case 'closed':
        return const Color(0xFFE65100);
      case 'awarded':
      case 'in_settlement':
      case 'partially_paid':
        return const Color(0xFF1565C0);
      case 'settled':
      case 'paid':
        return const Color(0xFF1B5E20);
      case 'cancelled':
      case 'no_award':
        return AppColors.error;
      default:
        return AppColors.textSecondary;
    }
  }

  Widget _statusPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label.toUpperCase().replaceAll('_', ' '),
        style: TextStyle(
          fontSize: AppTypography.of(context).statusChip,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildFilterToolbar() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          final fieldWidth = isWide ? 175.0 : double.infinity;

          return Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: fieldWidth,
                child: DropdownButtonFormField<String>(
                  initialValue: _filterMaterial,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Material',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('All Materials')),
                    DropdownMenuItem(value: 'plastic', child: Text('Plastic')),
                    DropdownMenuItem(value: 'paper', child: Text('Paper')),
                    DropdownMenuItem(value: 'metal', child: Text('Metal')),
                    DropdownMenuItem(value: 'glass', child: Text('Glass')),
                    DropdownMenuItem(value: 'e_waste', child: Text('E-Waste')),
                    DropdownMenuItem(value: 'organic', child: Text('Organic')),
                  ],
                  onChanged: (v) {
                    setState(() => _filterMaterial = v ?? '');
                    _loadAll();
                  },
                ),
              ),
              SizedBox(
                width: fieldWidth,
                child: DropdownButtonFormField<String>(
                  initialValue: _filterKind,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Kind',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('All Kinds')),
                    DropdownMenuItem(
                      value: 'individual',
                      child: Text('Individual'),
                    ),
                    DropdownMenuItem(
                      value: 'collective',
                      child: Text('Collective Pool'),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _filterKind = v ?? '');
                    _loadAll();
                  },
                ),
              ),
              SizedBox(
                width: fieldWidth,
                child: DropdownButtonFormField<String>(
                  initialValue: _filterStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('Default View')),
                    DropdownMenuItem(value: 'open', child: Text('Open')),
                    DropdownMenuItem(value: 'closed', child: Text('Closed')),
                    DropdownMenuItem(value: 'awarded', child: Text('Awarded')),
                    DropdownMenuItem(value: 'settled', child: Text('Settled')),
                  ],
                  onChanged: (v) {
                    setState(() => _filterStatus = v ?? '');
                    _loadAll();
                  },
                ),
              ),
              SizedBox(
                width: isWide ? 150 : double.infinity,
                child: TextField(
                  controller: _filterCityCtrl,
                  decoration: const InputDecoration(
                    labelText: 'City',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _loadAll(),
                ),
              ),
              SizedBox(
                width: isWide ? 120 : double.infinity,
                child: TextField(
                  controller: _filterMinQtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Min Qty',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _loadAll(),
                ),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => _loadAll(),
                icon: const Icon(Icons.filter_list_rounded, size: 18),
                label: const Text('Apply'),
              ),
              if (_filterMaterial.isNotEmpty ||
                  _filterKind.isNotEmpty ||
                  _filterStatus.isNotEmpty ||
                  _filterCityCtrl.text.isNotEmpty ||
                  _filterMinQtyCtrl.text.isNotEmpty)
                TextButton(
                  onPressed: () {
                    _filterCityCtrl.clear();
                    _filterMinQtyCtrl.clear();
                    setState(() {
                      _filterMaterial = '';
                      _filterKind = '';
                      _filterStatus = '';
                    });
                    _loadAll();
                  },
                  child: const Text('Clear'),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAuctionListOrTable(
    List<ScrapAuctionModel> auctions,
    bool isWide,
  ) {
    if (auctions.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: const Column(
          children: [
            Icon(Icons.gavel_rounded, size: 40, color: AppColors.textSecondary),
            SizedBox(height: 10),
            Text(
              'No scrap auctions found for the current filters.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    if (isWide) {
      return DesktopDataTableCard(
        minTableWidth: 680,
        columns: const [
          DataColumn(label: Text('Auction')),
          DataColumn(label: Text('Material')),
          DataColumn(label: Text('Reserve')),
          DataColumn(label: Text('Bids')),
          DataColumn(label: Text('Status')),
          DataColumn(label: Text('Action')),
        ],
        rows: auctions.map((a) {
          final selected = _selectedDetail?.id == a.id;
          return DataRow(
            selected: selected,
            onSelectChanged: (_) => _selectAuction(a),
            cells: [
              DataCell(
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${a.auctionCode} • ${a.auctionKind.toUpperCase()}',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).caption,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              DataCell(
                Text(
                  '${a.materialCategory.toUpperCase()} (${a.quantity} ${a.unit})',
                ),
              ),
              DataCell(Text('₹${a.reservePriceTotal}')),
              DataCell(Text('${a.bidCount}')),
              DataCell(_statusPill(a.status, _statusColor(a.status))),
              DataCell(
                TextButton(
                  onPressed: () => _selectAuction(a),
                  child: const Text('Inspect'),
                ),
              ),
            ],
          );
        }).toList(),
      );
    }

    return Column(
      children: auctions.map((a) {
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppConstants.radiusMd),
            border: Border.all(
              color: _selectedDetail?.id == a.id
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
                      a.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _statusPill(a.status, _statusColor(a.status)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${a.auctionCode} • ${a.auctionKind.toUpperCase()} • ${a.materialCategory.toUpperCase()} (${a.quantity} ${a.unit})',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Reserve ₹${a.reservePriceTotal} (₹${a.reservePricePerUnit}/${a.unit})',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: AppTypography.of(context).secondary,
                    ),
                  ),
                  Text(
                    'Sealed Bids: ${a.bidCount}',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () => _selectAuction(a, openSheetOnNarrow: true),
                    child: const Text('View Details'),
                  ),
                  if (_canBidOnAuction(a))
                    ElevatedButton(
                      style: AdaptiveButtonStyles.inlinePrimary,
                      onPressed: () => _openSubmitBidDialog(a),
                      child: Text(
                        a.myBid == null ? 'Submit Sealed Bid' : 'Revise Bid',
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildDetailInspector(ScrapAuctionModel detail) {
    final isOwnerOrAdmin =
        detail.sellerUserId == _currentUser?.id ||
        _currentUser?.role == UserRole.admin;
    final award = detail.award;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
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
                  detail.title,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              _statusPill(detail.status, _statusColor(detail.status)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${detail.auctionCode} • ${detail.auctionKind.toUpperCase()} • ${detail.materialCategory.toUpperCase()} (${detail.quantity} ${detail.unit})',
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
          if (detail.groupName != null) ...[
            const SizedBox(height: 4),
            Text(
              'Collective Group: ${detail.groupName}',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _infoChip(
                'Reserve',
                '₹${detail.reservePriceTotal} (₹${detail.reservePricePerUnit}/${detail.unit})',
              ),
              _infoChip('City', detail.city ?? 'Open'),
              _infoChip('Lot Locked', detail.lotLocked ? 'Yes' : 'No'),
              _infoChip('Bids', '${detail.bidCount}'),
            ],
          ),
          const SizedBox(height: 12),
          if (detail.sealedBidsHidden)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Confidential Sealed Bidding Active: Competitor bid identities and amounts remain hidden until closure.',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_canBidOnAuction(detail)) ...[
                ElevatedButton(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: () => _openSubmitBidDialog(detail),
                  child: Text(
                    detail.myBid == null ? 'Submit Sealed Bid' : 'Revise Bid',
                  ),
                ),
                if (detail.myBid != null && detail.myBid!.status == 'submitted')
                  OutlinedButton(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () async {
                      try {
                        await AuctionService.instance.withdrawBid(detail.id);
                        await _loadAll(keepSelectedId: detail.id);
                        _showSnack('Bid withdrawn before closure.');
                      } on EcosystemException catch (e) {
                        _showSnack(e.message, isError: true);
                      }
                    },
                    child: const Text('Withdraw Bid'),
                  ),
              ],
              if (isOwnerOrAdmin && detail.status == 'open') ...[
                ElevatedButton(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: () async {
                    try {
                      await AuctionService.instance.closeAuction(detail.id);
                      await _loadAll(keepSelectedId: detail.id);
                      _showSnack('Auction closed for offer comparison.');
                    } on EcosystemException catch (e) {
                      _showSnack(e.message, isError: true);
                    }
                  },
                  child: const Text('Close & Reveal Offers'),
                ),
                OutlinedButton(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: () async {
                    try {
                      await AuctionService.instance.cancelAuction(
                        detail.id,
                        'Cancelled by seller/admin',
                      );
                      await _loadAll(keepSelectedId: detail.id);
                      _showSnack('Auction cancelled & lot unlocked.');
                    } on EcosystemException catch (e) {
                      _showSnack(e.message, isError: true);
                    }
                  },
                  child: const Text('Cancel'),
                ),
              ],
              if (isOwnerOrAdmin && detail.status == 'closed')
                OutlinedButton(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: () async {
                    try {
                      await AuctionService.instance.markNoAward(detail.id);
                      await _loadAll(keepSelectedId: detail.id);
                      _showSnack(
                        'Closed without award; material lot released.',
                      );
                    } on EcosystemException catch (e) {
                      _showSnack(e.message, isError: true);
                    }
                  },
                  child: const Text('Reject All (No Award)'),
                ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ScrapDnaScreen(
                        initialSourceType: 'auction',
                        initialSourceId: detail.id,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                label: const Text('Trace ScrapDNA'),
              ),
            ],
          ),
          if (detail.myBid != null) ...[
            const Divider(height: 24),
            Text(
              'My Sealed Bid: ₹${detail.myBid!.bidAmountTotal} (₹${detail.myBid!.bidRatePerUnit}/${detail.unit}) • Rev #${detail.myBid!.revisionNumber} (${detail.myBid!.status.toUpperCase()})',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: AppTypography.of(context).secondary,
              ),
            ),
          ],
          if (!detail.sealedBidsHidden && detail.bids.isNotEmpty) ...[
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Offer Comparison',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).cardHeading,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (detail.hasTopTie)
                  _statusPill('Top Tie Detected', const Color(0xFFE65100)),
              ],
            ),
            const SizedBox(height: 8),
            ...detail.bids.map((b) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: b.status == 'accepted'
                      ? AppColors.primary.withValues(alpha: 0.08)
                      : AppColors.surfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: b.status == 'accepted'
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
                            '#${b.rank ?? '-'} ${b.facilityName ?? b.recyclerName ?? 'Verified Recycler'}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Text(
                          '₹${b.bidAmountTotal} (₹${b.bidRatePerUnit}/${detail.unit})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${b.facilityCity ?? '-'} • Verified: ${b.facilityVerified == true ? "Yes" : "No"} • Rev #${b.revisionNumber} • Status: ${b.status.toUpperCase()}${b.isTiedTop ? " • TIED" : ""}',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (b.conditionsNote != null &&
                        b.conditionsNote!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Terms: ${b.conditionsNote}',
                          style: TextStyle(
                            fontSize: AppTypography.of(context).secondary,
                          ),
                        ),
                      ),
                    if (isOwnerOrAdmin &&
                        detail.status == 'closed' &&
                        b.status == 'submitted') ...[
                      const SizedBox(height: 8),
                      ElevatedButton(
                        style: AdaptiveButtonStyles.inlinePrimary,
                        onPressed: () => _openAwardDialog(detail, b),
                        child: const Text('Select Winner & Award'),
                      ),
                    ],
                  ],
                ),
              );
            }),
          ],
          if (award != null) ...[
            const Divider(height: 24),
            Text(
              'Award & Settlement',
              style: TextStyle(
                fontSize: AppTypography.of(context).cardHeading,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Winner: ${award.facilityName ?? award.recyclerName ?? award.recyclerUserId} • Agreed ₹${award.agreedAmountTotal}',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: AppTypography.of(context).secondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Fulfillment: ${award.fulfillmentStatus.toUpperCase()} • Payment: ${award.paymentStatus.toUpperCase()} (Paid ₹${award.totalPaidAmount}, Due ₹${award.outstandingAmount})',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              detail.isHouseholdOrigin
                  ? 'Direction: Collector → Household'
                  : 'Direction: Recycler → Collector',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryDark,
              ),
            ),
            if (_awardPaymentOrders.any((o) => o.auctionAwardId == award.id)) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _awardPaymentOrders
                    .where((o) => o.auctionAwardId == award.id)
                    .map(
                      (o) => PaymentStatusBadge(
                        status: o.paymentStatus,
                        signatureStatus: o.signatureVerificationStatus,
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if ((award.recyclerUserId == _currentUser?.id ||
                        _currentUser?.role == UserRole.admin) &&
                    award.paymentStatus != 'paid')
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () async {
                      final outstanding =
                          double.tryParse(award.outstandingAmount) ?? 0.0;
                      if (outstanding <= 0) return;
                      final order = await showPaymentSettlementDialog(
                        context,
                        settlementType: 'auction_award',
                        auctionAwardId: award.id,
                        payerLabel: detail.isHouseholdOrigin
                            ? 'Collector (Payer)'
                            : '${award.facilityName ?? award.recyclerName ?? "Recycler"} (Payer)',
                        payeeLabel: detail.isHouseholdOrigin
                            ? '${award.sellerName ?? "Household"} (Payee)'
                            : '${award.sellerName ?? "Collector"} (Payee)',
                        maxAmountInr: outstanding,
                        allowPartialAmount: true,
                      );
                      if (order != null && mounted) {
                        await _loadAll(keepSelectedId: detail.id);
                      }
                    },
                    icon: const Icon(Icons.payments_outlined, size: 17),
                    label: Text(
                      detail.isHouseholdOrigin
                          ? 'Pay Household'
                          : 'Pay Collector',
                    ),
                  ),
                if (isOwnerOrAdmin &&
                    _awardPaymentOrders.any(
                      (o) =>
                          o.auctionAwardId == award.id &&
                          o.isPendingConfirmation,
                    ))
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () async {
                      final pendingOrder = _awardPaymentOrders.firstWhere(
                        (o) =>
                            o.auctionAwardId == award.id &&
                            o.isPendingConfirmation,
                      );
                      final confirmed = await showManualPaymentConfirmDialog(
                        context,
                        order: pendingOrder,
                      );
                      if (confirmed != null && mounted) {
                        await _loadAll(keepSelectedId: detail.id);
                      }
                    },
                    icon: const Icon(Icons.verified_outlined, size: 17),
                    label: const Text('Confirm Counterparty Payment'),
                  ),
                if (isOwnerOrAdmin && award.paymentStatus != 'paid')
                  OutlinedButton(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () => _openRecordPaymentDialog(award),
                    child: const Text('Record Settlement Payment'),
                  ),
                OutlinedButton.icon(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: () async {
                    try {
                      final receipt = await PaymentService.instance
                          .issueAuctionPaymentReceipt(award.id);
                      if (!mounted) return;
                      await showDigitalReceiptDialog(context, receipt);
                    } on PaymentApiException catch (e) {
                      _showSnack(e.message, isError: true);
                    }
                  },
                  icon: const Icon(Icons.receipt_long_outlined, size: 16),
                  label: const Text('Payment Receipt'),
                ),
                OutlinedButton.icon(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: () => showCreateDisputeDialog(
                    context,
                    subjectType: 'auction_award',
                    subjectId: award.id,
                    prefillTitle: 'Dispute on auction ${detail.auctionCode}',
                  ),
                  icon: const Icon(Icons.report_problem_outlined, size: 16),
                  label: const Text('Raise Dispute'),
                ),
                if (award.recyclerUserId == _currentUser?.id &&
                    award.fulfillmentStatus != 'weighed_and_received' &&
                    award.fulfillmentStatus != 'completed')
                  ElevatedButton(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () async {
                      try {
                        await AuctionService.instance.updateFulfillment(
                          auctionId: detail.id,
                          fulfillmentStatus: 'weighed_and_received',
                        );
                        await _loadAll(keepSelectedId: detail.id);
                        _showSnack(
                          detail.isHouseholdOrigin
                              ? 'Confirmed material weighment & pickup receipt.'
                              : 'Confirmed receipt & created recycler intake batch.',
                        );
                      } on EcosystemException catch (e) {
                        _showSnack(e.message, isError: true);
                      }
                    },
                    child: const Text('Confirm Weighed & Received'),
                  ),
              ],
            ),
            if (award.contributorPayouts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Collective Contributor Payout Allocations',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: AppTypography.of(context).body,
                ),
              ),
              const SizedBox(height: 6),
              ...award.contributorPayouts.map((p) {
                final canDistribute =
                    isOwnerOrAdmin &&
                    award.totalPaidAmount != '0.00' &&
                    p.payoutStatus != 'paid';
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${p.collectorName ?? p.collectorUserId} (${p.sharePercentage}%)',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: AppTypography.of(context).secondary,
                              ),
                            ),
                            Text(
                              'Qty ${p.contributedQuantity} • Allocated ₹${p.grossAllocatedAmount} • Paid ₹${p.paidAmount} • ${p.payoutStatus.toUpperCase().replaceAll('_', ' ')}',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).caption,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (canDistribute)
                        OutlinedButton(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: () => _openConfirmPayoutDialog(p),
                          child: const Text('Distribute'),
                        ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }

  Widget _infoChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontSize: AppTypography.of(context).secondary,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildAwardsAndPayoutsTab() {
    final summary = _awardsSummary;
    if (summary == null) {
      return const Center(child: Text('No award or payout records yet.'));
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        if (summary.contributorPayouts.isNotEmpty) ...[
          Text(
            'My Collective Payout Statements',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...summary.contributorPayouts.map(
            (p) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text(
                  'Share ${p.sharePercentage}% • Allocated ₹${p.grossAllocatedAmount}',
                ),
                subtitle: Text(
                  'Contributed ${p.contributedQuantity} • Paid ₹${p.paidAmount} • Due ₹${p.outstandingAmount}',
                ),
                trailing: _statusPill(
                  p.payoutStatus,
                  _statusColor(p.payoutStatus),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (summary.sellerAwards.isNotEmpty) ...[
          Text(
            'My Seller Auction Awards',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...summary.sellerAwards.map(
            (a) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text(
                  '${a.facilityName ?? a.recyclerName ?? a.recyclerUserId} • ₹${a.agreedAmountTotal}',
                ),
                subtitle: Text(
                  '${a.awardedQuantity} ${a.unit} • Fulfillment: ${a.fulfillmentStatus} • Paid ₹${a.totalPaidAmount}',
                ),
                trailing: a.paymentStatus != 'paid'
                    ? ElevatedButton(
                        style: AdaptiveButtonStyles.inlinePrimary,
                        onPressed: () => _openRecordPaymentDialog(a),
                        child: const Text('Pay'),
                      )
                    : _statusPill('PAID', const Color(0xFF1B5E20)),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (summary.recyclerAwards.isNotEmpty) ...[
          Text(
            'Won Recycler Awards',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...summary.recyclerAwards.map(
            (a) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text(
                  'Seller ${a.sellerName ?? a.sellerUserId} • ₹${a.agreedAmountTotal}',
                ),
                subtitle: Text(
                  '${a.awardedQuantity} ${a.unit} • Fulfillment: ${a.fulfillmentStatus} • Payment: ${a.paymentStatus}',
                ),
                trailing: _statusPill(
                  a.paymentStatus,
                  _statusColor(a.paymentStatus),
                ),
              ),
            ),
          ),
        ],
        if (summary.contributorPayouts.isEmpty &&
            summary.sellerAwards.isEmpty &&
            summary.recyclerAwards.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text(
                'No auction awards or payout statements recorded yet.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAuctionsTabBody(
    List<ScrapAuctionModel> auctions, {
    required bool showFilters,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 980;
        return RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              if (showFilters) ...[
                _buildFilterToolbar(),
                const SizedBox(height: 14),
              ],
              if (_isRecycler && _myRecyclerProfile?.isVerified != true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.warningContainer,
                      borderRadius: BorderRadius.circular(AppConstants.radiusMd),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        Text(
                          _myRecyclerProfile == null
                              ? 'Complete facility profile & one-time Admin verification to unlock Collector auction bidding.'
                              : 'Facility verification status: ${_myRecyclerProfile!.verificationStatus.toUpperCase()}. Verified facilities inspect and bid across all Collector auctions.',
                          style: TextStyle(
                            fontSize: AppTypography.of(context).secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        OutlinedButton(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const RecyclersScreen(),
                              ),
                            );
                            if (mounted) _loadAll();
                          },
                          child: const Text('Facility Verification'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              if (isWide)
                ResponsiveSplitView(
                  splitMinWidth: 960,
                  primaryFlex: 3,
                  secondaryFlex: 2,
                  primary: _buildAuctionListOrTable(auctions, true),
                  secondary: _isLoadingDetail
                      ? const Center(child: CircularProgressIndicator())
                      : (_selectedDetail != null
                            ? _buildDetailInspector(_selectedDetail!)
                            : const SizedBox.shrink()),
                )
              else
                _buildAuctionListOrTable(auctions, false),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAuthenticated = AuthService.instance.isAuthenticated;

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      appBar: AppBar(
        title: const Text(
          'Scrap Auctions',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (isAuthenticated && _canCreateAuction)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: _openCreateAuctionDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Auction'),
              ),
            ),
          if (isAuthenticated)
            IconButton(
              onPressed: () => _loadAll(),
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh',
            ),
        ],
        bottom: isAuthenticated
            ? TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(
                    text: _isCollector
                        ? 'Household Auctions (${_marketplaceAuctions.length})'
                        : 'Marketplace (${_marketplaceAuctions.length})',
                  ),
                  Tab(
                    text: _isRecycler
                        ? 'My Bids (${_myAuctions.length})'
                        : 'My Auctions (${_myAuctions.length})',
                  ),
                  const Tab(text: 'Awards & Payouts'),
                ],
              )
            : null,
      ),
      body: ResponsivePageContainer(
        desktopMaxWidth: 1400,
        child: !isAuthenticated
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.gavel_rounded,
                          size: 48,
                          color: AppColors.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Sign In to Access Scrap Auctions',
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Create sealed-bid auctions from your verified listings, compare recycler offers, and manage settlements after signing in.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () => Navigator.of(context)
                              .pushReplacement(
                                MaterialPageRoute<void>(
                                  builder: (_) => const LoginScreen(),
                                ),
                              ),
                          icon: const Icon(Icons.login_rounded),
                          label: const Text('Go to Sign In'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : _isLoading &&
                    _marketplaceAuctions.isEmpty &&
                    _myAuctions.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_isLoading)
                    const LinearProgressIndicator(minHeight: 3),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildAuctionsTabBody(
                          _marketplaceAuctions,
                          showFilters: true,
                        ),
                        _buildAuctionsTabBody(_myAuctions, showFilters: false),
                        _buildAwardsAndPayoutsTab(),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      ),
    );
  }
}
