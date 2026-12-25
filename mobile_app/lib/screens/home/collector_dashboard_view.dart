import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/auction_models.dart';
import '../../models/collector_business_models.dart';
import '../../models/collector_pooling_models.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../services/auction_service.dart';
import '../../services/auth_service.dart';
import '../../services/collector_business_service.dart';
import '../../services/collector_pooling_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/listing_service.dart';
import '../../services/offline_voice_store.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../collector_business/collector_business_screen.dart';
import '../collector_pooling/collector_pooling_screen.dart';
import '../kabadi_ai/kabadi_ai_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../pickups/pickups_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';
import '../valuation/valuation_screen.dart';
import '../worker_welfare/worker_hub_screen.dart';

/// Responsive, live-data-driven Collector (Kabadiwala) Dashboard.
///
/// Aggregates Collector Business Hub financials & stock, Pickup Queue,
/// Open Household Listings, Smart Pooling Matches, Active Auctions, Offline
/// Voice Queue status, and Worker Training/Welfare without fabricated metrics.
class CollectorDashboardView extends StatefulWidget {
  final ValueChanged<int> onSelectTab;

  const CollectorDashboardView({super.key, required this.onSelectTab});

  @override
  State<CollectorDashboardView> createState() => _CollectorDashboardViewState();
}

class _CollectorDashboardViewState extends State<CollectorDashboardView> {
  CollectorDashboardModel? _business;
  List<PickupRequestModel> _pickups = const [];
  List<PickupOfferModel> _offers = const [];
  List<WasteListingModel> _openListings = const [];
  List<RecommendedPoolModel> _poolMatches = const [];
  List<ScrapAuctionModel> _myAuctions = const [];
  int _pendingVoiceOpsCount = 0;

  bool _isLoading = false;
  bool _isSyncingPickups = false;
  String? _businessError;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadCollectorData();
    }
  }

  Future<void> _loadCollectorData() async {
    final user = AuthService.instance.currentUser;
    if (!AuthService.instance.isAuthenticated || user == null) return;

    setState(() {
      _isLoading = true;
      _businessError = null;
    });

    final businessFuture = CollectorBusinessService.instance
        .fetchDashboard(autoSync: true)
        .then<CollectorDashboardModel?>((value) => value)
        .catchError((Object e) {
          _businessError = e is EcosystemException
              ? e.message
              : 'Collector business metrics unavailable right now.';
          return null;
        });

    final pickupsFuture = EcosystemService.instance.fetchPickups().catchError(
      (_) => <PickupRequestModel>[],
    );
    final offersFuture = EcosystemService.instance.fetchOffers().catchError(
      (_) => <PickupOfferModel>[],
    );
    final listingsFuture = ListingService.instance
        .fetchListings(status: 'open')
        .catchError((_) => <WasteListingModel>[]);
    final matchesFuture = CollectorPoolingService.instance
        .fetchMyPoolMatches()
        .then((res) => res.recommendations)
        .catchError((_) => <RecommendedPoolModel>[]);
    final auctionsFuture = AuctionService.instance
        .fetchAuctions(mineOnly: true)
        .catchError((_) => <ScrapAuctionModel>[]);
    final voiceQueueFuture = OfflineVoiceStore.instance
        .loadQueue(user.id)
        .then((items) => items.where((op) => op.syncStatus != 'synced').length)
        .catchError((_) => 0);

    final results = await Future.wait<dynamic>([
      businessFuture,
      pickupsFuture,
      offersFuture,
      listingsFuture,
      matchesFuture,
      auctionsFuture,
      voiceQueueFuture,
    ]);

    if (!mounted) return;
    setState(() {
      _business = results[0] as CollectorDashboardModel?;
      _pickups = results[1] as List<PickupRequestModel>;
      _offers = results[2] as List<PickupOfferModel>;
      _openListings = results[3] as List<WasteListingModel>;
      _poolMatches = results[4] as List<RecommendedPoolModel>;
      _myAuctions = results[5] as List<ScrapAuctionModel>;
      _pendingVoiceOpsCount = results[6] as int;
      _isLoading = false;
    });
  }

  Future<void> _syncPickupsNow() async {
    if (_isSyncingPickups) return;
    setState(() => _isSyncingPickups = true);
    try {
      final res = await CollectorBusinessService.instance.syncPickups();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Synced: ${res.inventoryLotsCreated} stock lots, '
            '${res.ledgerEntriesCreated} new ledger entries.',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
      await _loadCollectorData();
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not sync completed pickups right now.'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSyncingPickups = false);
      }
    }
  }

  Future<void> _pushAndRefresh(Widget screen) async {
    await Navigator.of(context).push(PageTransitions.slideFadeRoute(screen));
    if (mounted) {
      _loadCollectorData();
    }
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning!';
    if (hour < 17) return 'Good afternoon!';
    return 'Good evening!';
  }

  List<PickupRequestModel> get _activePickups => _pickups.where((p) {
    final s = p.status.toLowerCase();
    return s != 'completed' && s != 'cancelled' && s != 'rejected';
  }).toList();

  List<PickupOfferModel> get _pendingOffers =>
      _offers.where((o) => o.status.toLowerCase() == 'pending').toList();

  int get _notificationCount =>
      _activePickups.length + _pendingOffers.length + _pendingVoiceOpsCount;

  void _openNotificationsDialog() {
    final activePickups = _activePickups;
    final pendingOffers = _pendingOffers;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.notifications_active_outlined, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('Collector Action Queue')),
          ],
        ),
        content: SizedBox(
          width: 440,
          child:
              activePickups.isEmpty &&
                  pendingOffers.isEmpty &&
                  _pendingVoiceOpsCount == 0
              ? const Text(
                  'No pending pickups, awaiting offers, or queued offline voice operations right now.',
                  style: TextStyle(color: AppColors.textSecondary),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_pendingVoiceOpsCount > 0) ...[
                        _CollectorQueueRow(
                          icon: Icons.cloud_upload_outlined,
                          color: AppColors.warning,
                          title: 'Offline Voice Operations Queued',
                          subtitle:
                              '$_pendingVoiceOpsCount spoken business record(s) awaiting sync',
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _pushAndRefresh(const KabadiAIScreen());
                          },
                        ),
                        if (activePickups.isNotEmpty ||
                            pendingOffers.isNotEmpty)
                          const Divider(height: 16),
                      ],
                      if (activePickups.isNotEmpty) ...[
                        Text(
                          'Active Pickups (${activePickups.length})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: AppTypography.of(context).body,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...activePickups
                            .take(4)
                            .map(
                              (p) => _CollectorQueueRow(
                                icon: Icons.local_shipping_outlined,
                                color: AppColors.primary,
                                title: p.listingTitle ?? 'Assigned Pickup',
                                subtitle:
                                    'Status: ${p.status.toUpperCase()}${p.scheduledWindow != null ? ' • ${p.scheduledWindow}' : ''}',
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _pushAndRefresh(const PickupsScreen());
                                },
                              ),
                            ),
                      ],
                      if (pendingOffers.isNotEmpty) ...[
                        if (activePickups.isNotEmpty) const Divider(height: 16),
                        Text(
                          'Pending Offers (${pendingOffers.length})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: AppTypography.of(context).body,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...pendingOffers
                            .take(4)
                            .map(
                              (o) => _CollectorQueueRow(
                                icon: Icons.local_offer_outlined,
                                color: AppColors.accent,
                                title: o.listingTitle ?? 'Household Listing',
                                subtitle:
                                    'Offered INR ${o.offeredRatePerKg.toStringAsFixed(2)}/kg',
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _pushAndRefresh(const WasteListingsScreen());
                                },
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          if (activePickups.isNotEmpty)
            ElevatedButton(
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: () {
                Navigator.of(ctx).pop();
                _pushAndRefresh(const PickupsScreen());
              },
              child: const Text('Open Pickups'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth > 1024;
    final isTablet = screenWidth > 600 && screenWidth <= 1024;

    return RefreshIndicator(
      onRefresh: _loadCollectorData,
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
                child: _buildHeader(userName: user?.name ?? 'Collector'),
              ),
              if (_isLoading && _business == null) ...[
                const SizedBox(height: 12),
                const ClipRRect(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                  child: LinearProgressIndicator(minHeight: 3),
                ),
              ],
              if (_pendingVoiceOpsCount > 0) ...[
                const SizedBox(height: 12),
                _buildOfflineVoiceBanner(),
              ],
              if (_businessError != null && _business == null) ...[
                const SizedBox(height: 12),
                _buildBusinessErrorBanner(_businessError!),
              ],
              const SizedBox(height: 16),
              FadeSlideEntrance(
                delay: const Duration(milliseconds: 50),
                child: _buildKpiSection(screenWidth: screenWidth),
              ),
              const SizedBox(height: 18),
              if (isDesktop)
                FadeSlideEntrance(
                  delay: const Duration(milliseconds: 90),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 7,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildDailyOperationsCard(isDesktopOrTablet: true),
                            const SizedBox(height: 16),
                            _buildWorkspacesGrid(columns: 2),
                            const SizedBox(height: 16),
                            _buildInventorySnapshotCard(),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildActivePickupsCard(),
                            const SizedBox(height: 16),
                            _buildOpenListingsCard(),
                            const SizedBox(height: 16),
                            _buildPoolMatchesCard(),
                            const SizedBox(height: 16),
                            _buildRecentTransactionsCard(),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _buildDailyOperationsCard(isDesktopOrTablet: isTablet),
                const SizedBox(height: 16),
                _buildWorkspacesGrid(columns: isTablet ? 2 : 1),
                const SizedBox(height: 16),
                _buildActivePickupsCard(),
                const SizedBox(height: 16),
                _buildInventorySnapshotCard(),
                const SizedBox(height: 16),
                _buildOpenListingsCard(),
                const SizedBox(height: 16),
                _buildPoolMatchesCard(),
                const SizedBox(height: 16),
                _buildRecentTransactionsCard(),
              ],
            ],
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
              '${_greeting()} $userName',
              style: TextStyle(
                fontSize: AppTypography.of(context).mainHeading,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Field Collection, Inventory, Pooling & Livelihood Operations',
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
              onPressed: _isSyncingPickups ? null : _syncPickupsNow,
              icon: _isSyncingPickups
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(_isSyncingPickups ? 'Syncing...' : 'Sync Pickups'),
            ),
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconButton.outlined(
                  tooltip: 'Action Queue & Notifications',
                  onPressed: _openNotificationsDialog,
                  icon: const Icon(Icons.notifications_outlined),
                ),
                if (_notificationCount > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.error,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$_notificationCount',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: AppTypography.of(context).statusChip,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            IconButton.outlined(
              tooltip: 'Refresh Collector Dashboard',
              onPressed: _isLoading ? null : _loadCollectorData,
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

  Widget _buildOfflineVoiceBanner() {
    return AppCard(
      backgroundColor: AppColors.warning.withValues(alpha: 0.1),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.mic_none_rounded, color: AppColors.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$_pendingVoiceOpsCount offline voice record(s) queued on this device awaiting sync.',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: AppTypography.of(context).secondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () => _pushAndRefresh(const KabadiAIScreen()),
            child: const Text('Review & Sync'),
          ),
        ],
      ),
    );
  }

  Widget _buildBusinessErrorBanner(String error) {
    return AppCard(
      backgroundColor: AppColors.error.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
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
            onPressed: _isLoading ? null : _loadCollectorData,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSection({required double screenWidth}) {
    final biz = _business;
    final kpis = [
      _CollectorKpiData(
        label: 'Available Stock',
        value: biz != null
            ? '${biz.availableInventoryKg.toStringAsFixed(1)} kg'
            : '—',
        subtitle: biz != null
            ? '${biz.inventoryLotsCount} lot(s) • ${biz.inventoryByMaterial.length} material(s)'
            : 'From collector inventory lots',
        icon: Icons.inventory_2_outlined,
        color: AppColors.primary,
        onTap: () => _pushAndRefresh(const CollectorBusinessScreen()),
      ),
      _CollectorKpiData(
        label: 'Active Pickups',
        value: '${_activePickups.length}',
        subtitle:
            '${_openListings.length} open household listing(s) • ${_pendingOffers.length} pending offer(s)',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF00695C),
        onTap: () => _pushAndRefresh(const PickupsScreen()),
      ),
      _CollectorKpiData(
        label: 'Net Business Balance',
        value: biz != null ? '₹${biz.netProfitInr.toStringAsFixed(0)}' : '—',
        subtitle: biz != null
            ? 'Rev ₹${biz.totalRevenueInr.toStringAsFixed(0)} • Exp ₹${biz.totalExpensesInr.toStringAsFixed(0)}'
            : 'Recorded sales & expenses',
        icon: Icons.account_balance_wallet_outlined,
        color: biz != null && biz.netProfitInr < 0
            ? AppColors.error
            : const Color(0xFF1B5E20),
        onTap: () => _pushAndRefresh(const CollectorBusinessScreen()),
      ),
      _CollectorKpiData(
        label: 'Pending Balances',
        value: biz != null
            ? '₹${biz.receivableBalanceInr.toStringAsFixed(0)} due in'
            : '—',
        subtitle: biz != null
            ? 'Payable ₹${biz.payableBalanceInr.toStringAsFixed(0)} • ${biz.contactsCount} contact(s)'
            : 'Customer & buyer accounts',
        icon: Icons.payments_outlined,
        color: AppColors.accent,
        onTap: () => _pushAndRefresh(const CollectorBusinessScreen()),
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
        final tileWidth = columns == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - (spacing * (columns - 1))) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: kpis
              .map(
                (kpi) => SizedBox(
                  width: tileWidth,
                  child: _CollectorKpiCard(kpi: kpi),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildDailyOperationsCard({required bool isDesktopOrTablet}) {
    return AppCard(
      backgroundColor: AppColors.primary.withValues(alpha: 0.06),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.bolt_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Daily Field & Voice Operations',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Accept household scrap, verify weighment, or log deals by voice (Marathi / Hindi / English)',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: () => _pushAndRefresh(const KabadiAIScreen()),
                icon: const Icon(Icons.mic_rounded, size: 18),
                label: Text(
                  _pendingVoiceOpsCount > 0
                      ? 'Voice Assistant ($_pendingVoiceOpsCount queued)'
                      : 'Voice Business Command',
                ),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => _pushAndRefresh(const WasteListingsScreen()),
                icon: const Icon(Icons.search_rounded, size: 18),
                label: Text('Browse Open Scrap (${_openListings.length})'),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => _pushAndRefresh(const PickupsScreen()),
                icon: const Icon(Icons.local_shipping_outlined, size: 18),
                label: Text('My Pickup Queue (${_activePickups.length})'),
              ),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => widget.onSelectTab(1),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('AI Scan Material'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspacesGrid({required int columns}) {
    final modules = [
      _CollectorModuleItem(
        title: 'Collector Business Hub',
        subtitle: 'Stock lots, purchase & sales ledger, customers, and daily cashbook',
        badge: _business != null
            ? '${_business!.inventoryLotsCount} stock lots'
            : null,
        icon: Icons.account_balance_wallet_outlined,
        color: const Color(0xFF1B5E20),
        onTap: () => _pushAndRefresh(const CollectorBusinessScreen()),
      ),
      _CollectorModuleItem(
        title: 'Collective Scrap Pooling',
        subtitle: 'Pool compatible stock with peer collectors & inspect smart matches',
        badge: _poolMatches.isNotEmpty
            ? '${_poolMatches.length} smart match(es)'
            : null,
        icon: Icons.workspaces_outline,
        color: const Color(0xFF00695C),
        onTap: () => _pushAndRefresh(const CollectorPoolingScreen()),
      ),
      _CollectorModuleItem(
        title: 'Scrap Auctions',
        subtitle:
            'List individual lots or committed pools for sealed recycler bids',
        badge: _myAuctions.isNotEmpty
            ? '${_myAuctions.length} auction(s)'
            : null,
        icon: Icons.gavel_rounded,
        color: const Color(0xFFE65100),
        onTap: () => _pushAndRefresh(const AuctionsScreen()),
      ),
      _CollectorModuleItem(
        title: 'Worker Training & Welfare',
        subtitle: 'Multilingual training courses, PPE checklists, safety & welfare info',
        icon: Icons.health_and_safety_outlined,
        color: const Color(0xFF2E7D32),
        onTap: () => _pushAndRefresh(const WorkerHubScreen()),
      ),
      _CollectorModuleItem(
        title: 'Net-Return Optimizer',
        subtitle: 'Compare direct buyer vs pooling vs auction net proceeds & negotiation',
        icon: Icons.trending_up_rounded,
        color: AppColors.primary,
        onTap: () => _pushAndRefresh(const NegotiationScreen()),
      ),
      _CollectorModuleItem(
        title: 'ScrapDNA Passports',
        subtitle:
            'Digital provenance custody history, weighment evidence & QR trace',
        icon: Icons.verified_user_outlined,
        color: const Color(0xFF00838F),
        onTap: () => _pushAndRefresh(const ScrapDnaScreen()),
      ),
      _CollectorModuleItem(
        title: 'Scrap Valuation',
        subtitle: 'Estimate scrap value ranges from verified material rates',
        icon: Icons.calculate_outlined,
        color: const Color(0xFF558B2F),
        onTap: () => _pushAndRefresh(const ValuationScreen()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Collector Workspaces & Differentiators',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 12.0;
            final cardWidth = columns <= 1
                ? constraints.maxWidth
                : (constraints.maxWidth - spacing) / 2;

            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: modules
                  .map(
                    (m) => SizedBox(
                      width: cardWidth,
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
                                  if (m.badge != null) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: m.color.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        m.badge!,
                                        style: TextStyle(
                                          color: m.color,
                                          fontSize: AppTypography.of(context)
                                              .statusChip,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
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

  Widget _buildInventorySnapshotCard() {
    final materials = _business?.inventoryByMaterial ?? const [];
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.category_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Available Material Inventory',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    _pushAndRefresh(const CollectorBusinessScreen()),
                child: const Text('Manage Stock'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (materials.isEmpty)
            Text(
              _business == null
                  ? 'Sign in and connect to load collector inventory lots.'
                  : 'No active inventory lots recorded yet. Complete pickups, add stock in Business Hub, or record collections with Voice Assistant.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: materials
                  .map(
                    (mat) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mat.materialCategory.toUpperCase(),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: AppTypography.of(context).statusChip,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${mat.availableQuantity.toStringAsFixed(1)} ${mat.unit} (${mat.lotCount} lot${mat.lotCount == 1 ? '' : 's'})',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: AppTypography.of(context).secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildActivePickupsCard() {
    final active = _activePickups;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.local_shipping_outlined,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Assigned & Active Pickups',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const PickupsScreen()),
                child: const Text('View All'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (active.isEmpty)
            Text(
              'No active pickups assigned. Browse open household listings to submit offers.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ...active
                .take(4)
                .map(
                  (p) => _CollectorQueueRow(
                    icon: Icons.schedule_rounded,
                    color: AppColors.primary,
                    title: p.listingTitle ?? 'Pickup Request',
                    subtitle:
                        '${p.status.toUpperCase()}${p.agreedRatePerKg != null ? ' • ₹${p.agreedRatePerKg!.toStringAsFixed(0)}/kg' : ''}',
                    onTap: () => _pushAndRefresh(const PickupsScreen()),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildOpenListingsCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.recycling_rounded, color: AppColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Open Household Listings',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const WasteListingsScreen()),
                child: const Text('Make Offers'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_openListings.isEmpty)
            Text(
              'No open household scrap listings visible right now.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ..._openListings
                .take(4)
                .map(
                  (item) => _CollectorQueueRow(
                    icon: Icons.local_offer_outlined,
                    color: AppColors.accent,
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

  Widget _buildPoolMatchesCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_outlined, color: Color(0xFF00695C)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Smart Pooling Recommendations',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    _pushAndRefresh(const CollectorPoolingScreen()),
                child: const Text('Open Pooling'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_poolMatches.isEmpty)
            Text(
              'No active pooling recommendations for your current inventory yet.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ..._poolMatches
                .take(3)
                .map(
                  (match) => _CollectorQueueRow(
                    icon: Icons.workspaces_outline,
                    color: const Color(0xFF00695C),
                    title:
                        '${match.materialCategory.toUpperCase()} • ${match.groupName}',
                    subtitle: match.matchReasons.isNotEmpty
                        ? match.matchReasons.first
                        : 'Compatibility score ${match.suitabilityScore.toStringAsFixed(0)}%',
                    onTap: () =>
                        _pushAndRefresh(const CollectorPoolingScreen()),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildRecentTransactionsCard() {
    final recent = _business?.recentTransactions ?? const [];
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.receipt_long_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recent Ledger & Cashbook',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    _pushAndRefresh(const CollectorBusinessScreen()),
                child: const Text('Full History'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (recent.isEmpty)
            Text(
              'No ledger or cashbook records logged yet.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ...recent
                .take(4)
                .map(
                  (tx) => _CollectorQueueRow(
                    icon: tx.sourceType.contains('sale')
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: tx.sourceType.contains('sale')
                        ? AppColors.primary
                        : AppColors.warning,
                    title:
                        '${tx.sourceType.toUpperCase()}${tx.materialCategory != null ? ' • ${tx.materialCategory}' : ''}',
                    subtitle:
                        '₹${tx.totalAmount.toStringAsFixed(0)}${tx.contactName != null ? ' • ${tx.contactName}' : ''} • ${tx.entryDate}',
                    onTap: () =>
                        _pushAndRefresh(const CollectorBusinessScreen()),
                  ),
                ),
        ],
      ),
    );
  }
}

class _CollectorKpiData {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _CollectorKpiData({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class _CollectorKpiCard extends StatelessWidget {
  final _CollectorKpiData kpi;

  const _CollectorKpiCard({required this.kpi});

  @override
  Widget build(BuildContext context) {
    return AppCard(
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
    );
  }
}

class _CollectorModuleItem {
  final String title;
  final String subtitle;
  final String? badge;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _CollectorModuleItem({
    required this.title,
    required this.subtitle,
    this.badge,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class _CollectorQueueRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _CollectorQueueRow({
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
