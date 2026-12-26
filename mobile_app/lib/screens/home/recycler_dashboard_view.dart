import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/auction_models.dart';
import '../../models/ecosystem_models.dart';
import '../../services/auction_service.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/notifications/notification_badge_button.dart';
import '../../widgets/payments/payment_settlement_dialog.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../onboarding/role_onboarding_screen.dart';
import '../payments/payments_screen.dart';
import '../pickups/pickups_screen.dart';
import '../recyclers/recyclers_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';
import '../valuation/valuation_screen.dart';
import '../worker_welfare/worker_hub_screen.dart';

/// Responsive, live-data-driven Recycler Dashboard.
///
/// Surfaces facility verification status, intake batches & processing stages,
/// won auction awards & Collector-mediated open sealed-bid auctions,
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

    final pickupsFuture = EcosystemService.instance.fetchPickups().catchError(
      (_) => <PickupRequestModel>[],
    );

    final results = await Future.wait<dynamic>([
      profileFuture,
      batchesFuture,
      openAuctionsFuture,
      awardsFuture,
      pickupsFuture,
    ]);

    if (!mounted) return;
    setState(() {
      _profile = results[0] as RecyclerProfileModel?;
      _batches = results[1] as List<RecyclerBatchModel>;
      _openAuctions = results[2] as List<ScrapAuctionModel>;
      _wonAwards = results[3] as List<AuctionAwardModel>;
      _pickups = results[4] as List<PickupRequestModel>;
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

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _loadRecyclerData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          16,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        child: ResponsivePageContainer(
          desktopMaxWidth: AppConstants.desktopMaxWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FadeSlideEntrance(
                child: _buildHeader(userName: user?.name ?? 'Recycler'),
              ),
              if (_isLoading && _batches.isEmpty && _wonAwards.isEmpty) ...[
                const SizedBox(height: 12),
                const ClipRRect(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                  child: LinearProgressIndicator(minHeight: 3),
                ),
                const SizedBox(height: 12),
                const SkeletonCardList(itemCount: 3, cardHeight: 96),
              ] else ...[
                const SizedBox(height: 12),
                FadeSlideEntrance(
                  delay: const Duration(milliseconds: 40),
                  child: _buildFacilityBanner(),
                ),
                if (_loadError != null) ...[
                  const SizedBox(height: 12),
                  _buildErrorBanner(_loadError!),
                ],
                const SizedBox(height: 16),
                FadeSlideEntrance(
                  delay: const Duration(milliseconds: 70),
                  child: _buildKpiSection(screenWidth: screenWidth),
                ),
                const SizedBox(height: 18),
                if (isDesktop)
                  FadeSlideEntrance(
                    delay: const Duration(milliseconds: 100),
                    child: Row(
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
                              _buildCollectorMediatedPolicyCard(),
                            ],
                          ),
                        ),
                      ],
                    ),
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
                  _buildCollectorMediatedPolicyCard(),
                  const SizedBox(height: 16),
                  _buildWorkspacesGrid(columns: isTablet ? 2 : 1),
                ],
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
              style: TextStyle(
                fontSize: AppTypography.of(context).mainHeading,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Facility Intake, Processing Stages, Auction Bidding & ScrapDNA Compliance',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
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
            const NotificationBadgeButton(tooltip: 'Recycler Notifications'),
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
    final status = profile?.verificationStatus ?? 'submitted';
    final verified = profile?.isVerified == true || status == 'verified';
    final rejected = status == 'rejected';
    final color = profile == null
        ? AppColors.warning
        : verified
        ? AppColors.primary
        : rejected
        ? AppColors.error
        : AppColors.warning;

    final statusHeading = profile == null
        ? 'Complete Your Recycler Facility Profile'
        : verified
        ? 'Verified Recycling Facility • ${profile.facilityName}'
        : rejected
        ? 'Verification Returned (${status.toUpperCase()}) • ${profile.facilityName}'
        : 'Verification ${status.toUpperCase()} • ${profile.facilityName}';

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
                : rejected
                ? Icons.report_problem_outlined
                : Icons.pending_actions_rounded,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusHeading,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: AppTypography.of(context).body,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  profile == null
                      ? 'Add accepted scrap categories, license, and verification evidence to unlock verified auction bidding.'
                      : '${profile.city ?? 'City not set'}${profile.area != null ? ', ${profile.area}' : ''} • Accepted: ${profile.acceptedCategories.isEmpty ? 'Not listed' : profile.acceptedCategories.join(', ')}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppTypography.of(context).secondary,
                  ),
                ),
                if (profile?.adminRemarks != null &&
                    profile!.adminRemarks!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Admin Note: ${profile.adminRemarks}',
                    style: TextStyle(
                      color: rejected ? AppColors.error : AppColors.textPrimary,
                      fontSize: AppTypography.of(context).secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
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
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
                fontSize: AppTypography.of(context).secondary,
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
        label: 'Linked Pickups',
        value: '${_pickups.length} intake(s)',
        subtitle: 'Collector handovers linked to your batches',
        icon: Icons.local_shipping_outlined,
        color: AppColors.accent,
        onTap: () => _pushAndRefresh(const PickupsScreen()),
      ),
    ];

    return ResponsiveGrid(
      mobileColumns: 1,
      tabletColumns: 2,
      desktopColumns: 4,
      spacing: 12,
      runSpacing: 12,
      children: kpis
          .map(
            (kpi) => AppCard(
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
                            fontSize: AppTypography.of(context).secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    kpi.value,
                    style: TextStyle(
                      fontSize: AppTypography.of(context).kpiValue,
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
                      fontSize: AppTypography.of(context).secondary,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildQuickActionsBanner() {
    return AppCard(
      backgroundColor: AppColors.primary.withValues(alpha: 0.06),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recycler Procurement & Processing Actions',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: AppTypography.of(context).cardHeading,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Place sealed bids on scrap auctions, record plant intake batches, or update processing milestones.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppTypography.of(context).secondary,
            ),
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
                onPressed: () => _pushAndRefresh(const PaymentsScreen()),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: Text(
                  _pendingSettlementAwards.isNotEmpty
                      ? 'Payments (${_pendingSettlementAwards.length} due)'
                      : 'Payments & Settlements',
                ),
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
              Expanded(
                child: Text(
                  'Facility Intake & Processing Batches',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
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
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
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
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: AppTypography.of(context).body,
                            ),
                          ),
                          Text(
                            'Stage: ${_stageLabel(batch.processingStage)}${batch.pickupId != null ? ' • Pickup Linked' : ''}',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: AppTypography.of(context).secondary,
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
                          style: TextStyle(
                            fontSize: AppTypography.of(context).statusChip,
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
              Expanded(
                child: Text(
                  'Awarded Lots & Receiving',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => _pushAndRefresh(const PaymentsScreen()),
                icon: const Icon(Icons.payments_outlined, size: 16),
                label: const Text('Payments'),
              ),
              TextButton.icon(
                onPressed: () => _pushAndRefresh(const AuctionsScreen()),
                icon: const Icon(Icons.gavel_rounded, size: 16),
                label: const Text('Auctions'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_wonAwards.isEmpty)
            Text(
              'No auction awards yet. Place verified bids on open individual or collective scrap auctions.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ..._wonAwards
                .take(4)
                .map(
                  (a) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _RecyclerFeedRow(
                        icon: Icons.check_circle_outline_rounded,
                        color: a.paymentStatus == 'paid'
                            ? AppColors.primary
                            : AppColors.warning,
                        title:
                            '${a.awardedQuantity} ${a.unit} • ₹${a.agreedAmountTotal}',
                        subtitle:
                            'Fulfillment: ${a.fulfillmentStatus.toUpperCase()} • Payment: ${a.paymentStatus.toUpperCase()} (Due ₹${a.outstandingAmount})',
                        onTap: () => _pushAndRefresh(const PaymentsScreen()),
                      ),
                      if (a.paymentStatus != 'paid')
                        Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: TextButton.icon(
                              onPressed: () async {
                                final due =
                                    double.tryParse(a.outstandingAmount) ?? 0.0;
                                if (due <= 0) return;
                                final order = await showPaymentSettlementDialog(
                                  context,
                                  settlementType: 'auction_award',
                                  auctionAwardId: a.id,
                                  payerLabel:
                                      '${a.facilityName ?? a.recyclerName ?? "Recycler"} (Payer)',
                                  payeeLabel:
                                      '${a.sellerName ?? "Collector"} (Payee)',
                                  maxAmountInr: due,
                                  allowPartialAmount: true,
                                );
                                if (order != null && mounted) {
                                  _loadRecyclerData();
                                }
                              },
                              icon: const Icon(
                                Icons.payments_outlined,
                                size: 16,
                              ),
                              label: const Text('Pay Collector'),
                            ),
                          ),
                        ),
                    ],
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
              Expanded(
                child: Text(
                  'Open Scrap Auctions',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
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
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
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

  Widget _buildCollectorMediatedPolicyCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      backgroundColor: AppColors.primary.withValues(alpha: 0.04),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shield_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Collector-Mediated Procurement',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Recyclers source verified lots exclusively through Collector and Collective Pool auctions. Private household contacts and raw doorstep listings remain protected.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppTypography.of(context).secondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: AdaptiveButtonStyles.inlineOutlined,
            onPressed: () => _pushAndRefresh(const AuctionsScreen()),
            icon: const Icon(Icons.gavel_rounded, size: 17),
            label: const Text('Explore Collector Auctions'),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspacesGrid({required int columns}) {
    final modules = [
      _RecyclerModuleItem(
        title: 'Scrap Auctions',
        subtitle: 'Bid confidentially on collector and pooled scrap lots',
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
        title: 'Payments & Settlements',
        subtitle:
            'Pay awarded collector auctions, confirm UPI/cash & view HMAC receipts',
        icon: Icons.payments_outlined,
        color: AppColors.primaryDark,
        onTap: () => _pushAndRefresh(const PaymentsScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Digital Receipts Archive',
        subtitle: 'Search all Recycler → Collector settlement receipts',
        icon: Icons.receipt_long_rounded,
        color: const Color(0xFF37474F),
        onTap: () => _pushAndRefresh(const DigitalReceiptsScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Complaint & Dispute Centre',
        subtitle: 'Report batch quality/weight mismatches, awards or settlement issues',
        icon: Icons.report_problem_outlined,
        color: AppColors.error,
        onTap: () => _pushAndRefresh(const DisputeCentreScreen()),
      ),
      _RecyclerModuleItem(
        title: 'Recycler Onboarding Guide',
        subtitle: 'Collector-mediated procurement rules, batches & settlement checklist',
        icon: Icons.checklist_rtl_rounded,
        color: const Color(0xFF2E7D32),
        onTap: () => _pushAndRefresh(const RoleOnboardingScreen()),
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
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: AppTypography.of(context).body,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    m.subtitle,
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: AppTypography.of(context)
                                          .secondary,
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppConstants.minTouchTarget,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: AppTypography.of(context).body,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
