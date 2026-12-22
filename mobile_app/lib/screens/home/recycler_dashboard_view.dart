import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/auction_models.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../services/auction_service.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/listing_service.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../kabadi_ai/kabadi_ai_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../pickups/pickups_screen.dart';
import '../recyclers/recyclers_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';
import '../valuation/valuation_screen.dart';
import '../worker_welfare/worker_hub_screen.dart';

/// Responsive, live-data-driven Recycler Dashboard.
///
/// Surfaces facility verification status, intake batches & processing stages,
/// won auction awards & open sealed-bid auctions, compatible open listings,
/// ScrapDNA traceability, and worker safety & training resources.
class RecyclerDashboardView extends StatefulWidget {
  final ValueChanged<int> onSelectTab;

  const RecyclerDashboardView({super.key, required this.onSelectTab});

  @override
  State<RecyclerDashboardView> createState() => _RecyclerDashboardViewState();
}

class _RecyclerDashboardViewState extends State<RecyclerDashboardView> {
  RecyclerProfileModel? _profile;
  List<RecyclerBatchModel> _batches = const [];
  List<ScrapAuctionModel> _openAuctions = const [];
  List<AuctionAwardModel> _wonAwards = const [];
  List<WasteListingModel> _openListings = const [];
  List<PickupRequestModel> _pickups = const [];

  bool _isLoading = false;
  String? _loadError;
  String? _updatingBatchId;

  static const List<MapEntry<String, String>> _stageOptions = [
    MapEntry('received', 'Received'),
    MapEntry('quality_inspected', 'Quality Inspected'),
    MapEntry('sorting', 'Sorting'),
    MapEntry('processed', 'Processed'),
    MapEntry('recycled_recovered', 'Recycled / Recovered'),
    MapEntry('dispatched', 'Dispatched'),
    MapEntry('rejected_disposed', 'Rejected / Disposed'),
  ];

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadRecyclerData();
    }
  }

  Future<void> _loadRecyclerData() async {
    if (!AuthService.instance.isAuthenticated) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    String? batchErr;
    final profileFuture = EcosystemService.instance
        .fetchMyRecyclerProfile()
        .catchError((_) => null);

    final batchesFuture = EcosystemService.instance
        .fetchRecyclerBatches()
        .catchError((Object e) {
          if (e is EcosystemException) {
            batchErr = e.message;
          }
          return <RecyclerBatchModel>[];
        });

    final openAuctionsFuture = AuctionService.instance
        .fetchAuctions(status: 'open')
        .catchError((_) => <ScrapAuctionModel>[]);

    final awardsFuture = AuctionService.instance
        .fetchMyAwards()
        .then((res) => res.recyclerAwards)
        .catchError((_) => <AuctionAwardModel>[]);

    final listingsFuture = ListingService.instance
        .fetchListings(status: 'open')
        .catchError((_) => <WasteListingModel>[]);

    final pickupsFuture = EcosystemService.instance.fetchPickups().catchError(
      (_) => <PickupRequestModel>[],
    );

    final results = await Future.wait<dynamic>([
      profileFuture,
      batchesFuture,
      openAuctionsFuture,
      awardsFuture,
      listingsFuture,
      pickupsFuture,
    ]);

    if (!mounted) return;
    setState(() {
      _profile = results[0] as RecyclerProfileModel?;
      _batches = results[1] as List<RecyclerBatchModel>;
      _openAuctions = results[2] as List<ScrapAuctionModel>;
      _wonAwards = results[3] as List<AuctionAwardModel>;
      _openListings = results[4] as List<WasteListingModel>;
      _pickups = results[5] as List<PickupRequestModel>;
      _loadError = batchErr;
      _isLoading = false;
    });
  }

  Future<void> _updateBatchStage(
    RecyclerBatchModel batch,
    String newStage,
  ) async {
    if (_updatingBatchId != null) return;
    setState(() => _updatingBatchId = batch.id);
    try {
      final updated = await EcosystemService.instance.updateRecyclerBatchStage(
        batchId: batch.id,
        stage: newStage,
      );
      if (!mounted) return;
      setState(() {
        _batches = _batches
            .map((b) => b.id == updated.id ? updated : b)
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Batch ${updated.materialCategory.toUpperCase()} moved to ${_stageLabel(updated.processingStage)}.',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingBatchId = null);
      }
    }
  }

  Future<void> _pushAndRefresh(Widget screen) async {
    await Navigator.of(context).push(PageTransitions.slideFadeRoute(screen));
    if (mounted) {
      _loadRecyclerData();
    }
  }

  String _stageLabel(String raw) {
    for (final entry in _stageOptions) {
      if (entry.key == raw) return entry.value;
    }
    return raw.replaceAll('_', ' ');
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning!';
    if (hour < 17) return 'Good afternoon!';
    return 'Good evening!';
  }

  double get _totalIntakeKg =>
      _batches.fold<double>(0.0, (sum, b) => sum + b.intakeWeightKg);

  double get _processedOrRecoveredKg => _batches
      .where(
        (b) =>
            b.processingStage == 'processed' ||
            b.processingStage == 'recycled_recovered' ||
            b.processingStage == 'dispatched',
      )
      .fold<double>(0.0, (sum, b) => sum + b.intakeWeightKg);

  List<RecyclerBatchModel> get _activeBatches => _batches
      .where(
        (b) =>
            b.processingStage != 'recycled_recovered' &&
            b.processingStage != 'dispatched' &&
            b.processingStage != 'rejected_disposed',
      )
      .toList();

  List<AuctionAwardModel> get _pendingSettlementAwards => _wonAwards
      .where((a) => a.paymentStatus.toLowerCase() != 'settled')
      .toList();

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth > 1024;
    final isTablet = screenWidth > 600 && screenWidth <= 1024;

    return RefreshIndicator(
      onRefresh: _loadRecyclerData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          screenWidth > 600 ? 24 : 16,
          16,
          screenWidth > 600 ? 24 : 16,
          32,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1340),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(userName: user?.name ?? 'Recycler'),
                const SizedBox(height: 12),
                _buildFacilityBanner(),
                if (_loadError != null) ...[
                  const SizedBox(height: 12),
                  _buildErrorBanner(_loadError!),
                ],
                const SizedBox(height: 16),
                _buildKpiSection(screenWidth: screenWidth),
                const SizedBox(height: 18),
                if (isDesktop)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 7,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildQuickActionsBanner(),
                            const SizedBox(height: 16),
                            _buildIntakeBatchesCard(),
                            const SizedBox(height: 16),
                            _buildWorkspacesGrid(columns: 2),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildWonAwardsCard(),
                            const SizedBox(height: 16),
                            _buildOpenAuctionsCard(),
                            const SizedBox(height: 16),
                            _buildCompatibleListingsCard(),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  _buildQuickActionsBanner(),
                  const SizedBox(height: 16),
                  _buildIntakeBatchesCard(),
                  const SizedBox(height: 16),
                  _buildWonAwardsCard(),
                  const SizedBox(height: 16),
                  _buildOpenAuctionsCard(),
                  const SizedBox(height: 16),
                  _buildCompatibleListingsCard(),
                  const SizedBox(height: 16),
                  _buildWorkspacesGrid(columns: isTablet ? 2 : 1),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader({required String userName}) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      runAlignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_greeting()} ${_profile?.facilityName.isNotEmpty == true ? _profile!.facilityName : userName}',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Facility Intake, Processing Stages, Auction Bidding & ScrapDNA Compliance',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              style: AdaptiveButtonStyles.inlineOutlined,
              onPressed: () => _pushAndRefresh(const AuctionsScreen()),
              icon: const Icon(Icons.gavel_rounded, size: 18),
              label: Text('Browse Auctions (${_openAuctions.length})'),
            ),
            IconButton.outlined(
              tooltip: 'Refresh Recycler Dashboard',
              onPressed: _isLoading ? null : _loadRecyclerData,
              icon: _isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFacilityBanner() {
    final profile = _profile;
    final verified = profile?.isVerified == true;
    final color = profile == null
        ? AppColors.warning
        : verified
        ? AppColors.primary
        : AppColors.warning;

    return AppCard(
      backgroundColor: color.withValues(alpha: 0.08),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            profile == null
                ? Icons.factory_outlined
                : verified
                ? Icons.verified_rounded
                : Icons.pending_actions_rounded,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile == null
                      ? 'Complete Your Recycler Facility Profile'
                      : verified
                      ? 'Verified Recycling Facility • ${profile.facilityName}'
                      : 'Verification Pending • ${profile.facilityName}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  profile == null
                      ? 'Add accepted scrap categories, city, and doorstep pickup preferences to unlock verified auction bidding.'
                      : '${profile.city ?? 'City not set'}${profile.area != null ? ', ${profile.area}' : ''} • Accepted: ${profile.acceptedCategories.isEmpty ? 'Not listed' : profile.acceptedCategories.join(', ')}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: AdaptiveButtonStyles.inlineOutlined,
            onPressed: () => _pushAndRefresh(const RecyclersScreen()),
            child: Text(profile == null ? 'Set Up Facility' : 'My Facility'),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return AppCard(
      backgroundColor: AppColors.error.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: AdaptiveButtonStyles.inlineOutlined,
            onPressed: _isLoading ? null : _loadRecyclerData,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSection({required double screenWidth}) {
    final kpis = [
      _RecyclerKpi(
        label: 'Total Intake Batches',
        value: '${_batches.length} (${_totalIntakeKg.toStringAsFixed(1)} kg)',
        subtitle: '${_activeBatches.length} active batch(es) in processing',
        icon: Icons.factory_outlined,
        color: AppColors.primary,
        onTap: () => _pushAndRefresh(const RecyclersScreen()),
      ),
      _RecyclerKpi(
        label: 'Processed / Recovered',
        value: '${_processedOrRecoveredKg.toStringAsFixed(1)} kg',
        subtitle: 'Batches in processed, recovered, or dispatched stages',
        icon: Icons.recycling_rounded,
        color: const Color(0xFF00695C),
        onTap: () => _pushAndRefresh(const ScrapDnaScreen()),
      ),
      _RecyclerKpi(
        label: 'Auctions & Won Lots',
        value: '${_wonAwards.length} won • ${_openAuctions.length} open',
        subtitle:
            '${_pendingSettlementAwards.length} award(s) pending settlement',
        icon: Icons.gavel_rounded,
        color: const Color(0xFFE65100),
        onTap: () => _pushAndRefresh(const AuctionsScreen()),
      ),
      _RecyclerKpi(
        label: 'Feed & Pickups',
        value: '${_openListings.length} open lots',
        subtitle: '${_pickups.length} linked pickup record(s)',
        icon: Icons.local_shipping_outlined,
        color: AppColors.accent,
        onTap: () => _pushAndRefresh(const PickupsScreen()),
      ),
    ];

    final columns = screenWidth > 1024
        ? 4
        : screenWidth > 600
        ? 2
        : 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 12.0;
        final width = columns <= 1
            ? constraints.maxWidth
            : (constraints.maxWidth - (spacing * (columns - 1))) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: kpis
              .map(
                (kpi) => SizedBox(
                  width: width,
                  child: AppCard(
                    onTap: kpi.onTap,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: kpi.color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(kpi.icon, color: kpi.color, size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                kpi.label,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          kpi.value,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          kpi.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildQuickActionsBanner() {
    return AppCard(
      backgroundColor: AppColors.primary.withValues(alpha: 0.06),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recycler Procurement & Processing Actions',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'Place sealed bids on scrap auctions, record plant intake batches, or update processing milestones.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: () => _pushAndRefresh(const AuctionsScreen()),
                icon: const Icon(Icons.gavel_rounded, size: 18),
                label: Text('Open Scrap Auctions (${_openAuctions.length})'),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => _pushAndRefresh(const RecyclersScreen()),
                icon: const Icon(Icons.factory_outlined, size: 18),
                label: const Text('Record Intake / Facility'),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => _pushAndRefresh(const WasteListingsScreen()),
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: Text('Eligible Listings (${_openListings.length})'),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => _pushAndRefresh(const ScrapDnaScreen()),
                icon: const Icon(Icons.verified_user_outlined, size: 18),
                label: const Text('Verify ScrapDNA'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildIntakeBatchesCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.layers_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Facility Intake & Processing Batches',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const RecyclersScreen()),
                child: const Text('Manage All'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_batches.isEmpty)
            Text(
              'No facility intake batches recorded yet. Record an intake batch from verified pickups or awarded auctions in My Facility.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            )
          else
            ..._batches.take(5).map((batch) {
              final busy = _updatingBatchId == batch.id;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.inventory_outlined,
                        color: AppColors.primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${batch.materialCategory.toUpperCase()} • ${batch.intakeWeightKg.toStringAsFixed(1)} kg',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'Stage: ${_stageLabel(batch.processingStage)}${batch.pickupId != null ? ' • Pickup Linked' : ''}',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PopupMenuButton<String>(
                      enabled: !busy,
                      tooltip: 'Update processing stage',
                      onSelected: (stage) => _updateBatchStage(batch, stage),
                      itemBuilder: (_) => _stageOptions
                          .map(
                            (opt) => PopupMenuItem<String>(
                              value: opt.key,
                              child: Row(
                                children: [
                                  if (batch.processingStage == opt.key)
                                    const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: AppColors.primary,
                                    )
                                  else
                                    const SizedBox(width: 16),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      opt.value,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                      child: Chip(
                        label: Text(
                          busy ? 'Updating...' : 'Stage ▾',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildWonAwardsCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_outlined, color: Color(0xFFE65100)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Awarded Lots & Receiving',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const AuctionsScreen()),
                child: const Text('Auctions'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_wonAwards.isEmpty)
            Text(
              'No auction awards yet. Place verified bids on open individual or collective scrap auctions.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            )
          else
            ..._wonAwards
                .take(4)
                .map(
                  (a) => _RecyclerFeedRow(
                    icon: Icons.check_circle_outline_rounded,
                    color: a.paymentStatus == 'settled'
                        ? AppColors.primary
                        : AppColors.warning,
                    title:
                        '${a.awardedQuantity} ${a.unit} • ₹${a.agreedAmountTotal}',
                    subtitle:
                        'Fulfillment: ${a.fulfillmentStatus.toUpperCase()} • Payment: ${a.paymentStatus.toUpperCase()}',
                    onTap: () => _pushAndRefresh(const AuctionsScreen()),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildOpenAuctionsCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.gavel_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Open Scrap Auctions',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const AuctionsScreen()),
                child: const Text('Place Bid'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_openAuctions.isEmpty)
            Text(
              'No open auctions available right now.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            )
          else
            ..._openAuctions
                .take(4)
                .map(
                  (auc) => _RecyclerFeedRow(
                    icon: Icons.sell_outlined,
                    color: const Color(0xFFE65100),
                    title: auc.title,
                    subtitle:
                        '${auc.materialCategory.toUpperCase()} • ${auc.quantity} ${auc.unit} • Reserve ₹${auc.reservePriceTotal}',
                    onTap: () => _pushAndRefresh(const AuctionsScreen()),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildCompatibleListingsCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.recycling_rounded, color: Color(0xFF00695C)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Available Scrap Listings',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const WasteListingsScreen()),
                child: const Text('View Feed'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_openListings.isEmpty)
            Text(
              'No open listings found right now.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            )
          else
            ..._openListings
                .take(4)
                .map(
                  (item) => _RecyclerFeedRow(
                    icon: Icons.inventory_2_outlined,
                    color: const Color(0xFF00695C),
                    title: item.title,
                    subtitle:
                        '${item.category} • ~${item.estimatedWeightKg.toStringAsFixed(1)} kg${item.city != null ? ' • ${item.city}' : ''}',
                    onTap: () => _pushAndRefresh(const WasteListingsScreen()),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildWorkspacesGrid({required int columns}) {
    final modules = [
      _RecyclerModuleItem(
        title: 'Scrap Auctions',
        subtitle: 'Bid confidentially on household and pooled collector lots',
        icon: Icons.gavel_rounded,
        color: const Color(0xFFE65100),
        onTap: () => _pushAndRefresh(const AuctionsScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Safety & Training Resources',
        subtitle: 'Plant safety compliance, PPE training & multilingual worker guides',
        icon: Icons.health_and_safety_outlined,
        color: const Color(0xFF2E7D32),
        onTap: () => _pushAndRefresh(const WorkerHubScreen(initialTab: 1)),
      ),
      _RecyclerModuleItem(
        title: 'ScrapDNA Passports',
        subtitle: 'Audit provenance custody chains & verify material passports',
        icon: Icons.verified_user_outlined,
        color: const Color(0xFF00838F),
        onTap: () => _pushAndRefresh(const ScrapDnaScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Net-Return & Negotiation',
        subtitle:
            'Review price benchmarks, transport cost & fair settlement offers',
        icon: Icons.trending_up_rounded,
        color: AppColors.primary,
        onTap: () => _pushAndRefresh(const NegotiationScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Material Valuation',
        subtitle: 'Check indicative scrap pricing before bidding or intake',
        icon: Icons.calculate_outlined,
        color: const Color(0xFF558B2F),
        onTap: () => _pushAndRefresh(const ValuationScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Kabadi AI Assistant',
        subtitle: 'Ask recycling & grading questions in EN / HI / MR',
        icon: Icons.smart_toy_outlined,
        color: const Color(0xFF1565C0),
        onTap: () => _pushAndRefresh(const KabadiAIScreen()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recycler Tools & Compliance',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 12.0;
            final width = columns <= 1
                ? constraints.maxWidth
                : (constraints.maxWidth - spacing) / 2;

            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: modules
                  .map(
                    (m) => SizedBox(
                      width: width,
                      child: AppCard(
                        onTap: m.onTap,
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: m.color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(m.icon, color: m.color, size: 22),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    m.subtitle,
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 12.5,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}

class _RecyclerKpi {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _RecyclerKpi({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class _RecyclerModuleItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _RecyclerModuleItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class _RecyclerFeedRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _RecyclerFeedRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
