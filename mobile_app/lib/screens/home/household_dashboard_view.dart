import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/listing_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../pickups/pickups_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';
import '../valuation/valuation_screen.dart';
import 'household_history_screen.dart';

/// Responsive, live-data-driven Household Dashboard (Chunk 1).
///
/// Reuses existing FastAPI endpoints ([EcosystemService] & [ListingService])
/// across Mobile (<=600px), Tablet (600-1024px), and Desktop/Web (>1024px)
/// without introducing Collector/Recycler/Admin-only modules or fabricated KPIs.
class HouseholdDashboardView extends StatefulWidget {
  final ValueChanged<int> onSelectTab;

  const HouseholdDashboardView({super.key, required this.onSelectTab});

  @override
  State<HouseholdDashboardView> createState() => _HouseholdDashboardViewState();
}

class _HouseholdDashboardViewState extends State<HouseholdDashboardView> {
  AnalyticsSummaryModel? _analytics;
  List<WasteListingModel> _myListings = const [];
  List<PickupRequestModel> _myPickups = const [];
  List<PickupOfferModel> _myOffers = const [];
  bool _isLoading = false;
  String? _analyticsError;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadHouseholdData();
    }
  }

  Future<void> _loadHouseholdData() async {
    if (!AuthService.instance.isAuthenticated) return;
    setState(() {
      _isLoading = true;
      _analyticsError = null;
    });

    try {
      final summaryFuture = EcosystemService.instance.fetchAnalyticsSummary();
      final listingsFuture = ListingService.instance
          .fetchListings(mineOnly: true)
          .catchError((_) => <WasteListingModel>[]);
      final pickupsFuture = EcosystemService.instance.fetchPickups().catchError(
        (_) => <PickupRequestModel>[],
      );
      final offersFuture = EcosystemService.instance.fetchOffers().catchError(
        (_) => <PickupOfferModel>[],
      );

      final summary = await summaryFuture;
      final secondary = await Future.wait([
        listingsFuture,
        pickupsFuture,
        offersFuture,
      ]);

      if (!mounted) return;
      setState(() {
        _analytics = summary;
        _myListings = secondary[0] as List<WasteListingModel>;
        _myPickups = secondary[1] as List<PickupRequestModel>;
        _myOffers = secondary[2] as List<PickupOfferModel>;
        _isLoading = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _analyticsError = e.message;
        _isLoading = false;
      });
    }
  }

  String _getTimeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning!';
    if (hour < 17) return 'Good afternoon!';
    return 'Good evening!';
  }

  List<PickupOfferModel> get _pendingOffers =>
      _myOffers.where((o) => o.status.toLowerCase() == 'pending').toList();

  List<PickupRequestModel> get _activePickups => _myPickups.where((p) {
    final s = p.status.toLowerCase();
    return s != 'completed' && s != 'cancelled' && s != 'rejected';
  }).toList();

  int get _notificationCount => _pendingOffers.length + _activePickups.length;

  void _openNotificationsDialog() {
    final pendingOffers = _pendingOffers;
    final activePickups = _activePickups;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.notifications_active_outlined, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('Household Notifications')),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: pendingOffers.isEmpty && activePickups.isEmpty
              ? const Text(
                  'No pending collector offers or active pickup updates right now.',
                  style: TextStyle(color: AppColors.textSecondary),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (pendingOffers.isNotEmpty) ...[
                        Text(
                          'Pending Collector Offers (${pendingOffers.length})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: AppTypography.of(context).body,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...pendingOffers
                            .take(5)
                            .map(
                              (o) => _ClickableFeedRow(
                                icon: Icons.local_offer_outlined,
                                iconColor: AppColors.warning,
                                title: o.listingTitle ?? 'Scrap Listing Offer',
                                subtitle:
                                    '${o.kabadiwalaName ?? 'Collector'} offered INR ${o.offeredRatePerKg.toStringAsFixed(2)}/kg',
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _pushAndRefresh(const WasteListingsScreen());
                                },
                              ),
                            ),
                      ],
                      if (activePickups.isNotEmpty) ...[
                        if (pendingOffers.isNotEmpty) const Divider(height: 16),
                        Text(
                          'Active Pickups (${activePickups.length})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: AppTypography.of(context).body,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...activePickups
                            .take(5)
                            .map(
                              (p) => _ClickableFeedRow(
                                icon: Icons.local_shipping_outlined,
                                iconColor: AppColors.primary,
                                title: p.listingTitle ?? 'Scheduled Pickup',
                                subtitle:
                                    'Status: ${p.status.toUpperCase()}${p.scheduledWindow != null ? ' • ${p.scheduledWindow}' : ''}',
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _pushAndRefresh(const PickupsScreen());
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
          if (pendingOffers.isNotEmpty || activePickups.isNotEmpty)
            ElevatedButton(
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: () {
                Navigator.of(ctx).pop();
                _pushAndRefresh(
                  activePickups.isNotEmpty
                      ? const PickupsScreen()
                      : const WasteListingsScreen(),
                );
              },
              child: Text(
                activePickups.isNotEmpty ? 'View Pickups' : 'Review Offers',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pushAndRefresh(Widget screen) async {
    await Navigator.of(context).push(PageTransitions.slideFadeRoute(screen));
    if (mounted && AuthService.instance.isAuthenticated) {
      await _loadHouseholdData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isAuthenticated = AuthService.instance.isAuthenticated;

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _loadHouseholdData,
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
                  child: _buildHeader(context, user, isAuthenticated),
                ),
                if (_isLoading) ...[
                  const SizedBox(height: 12),
                  const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                    child: LinearProgressIndicator(minHeight: 3),
                  ),
                ],
                if (!isAuthenticated) ...[
                  const SizedBox(height: 14),
                  _buildGuestBanner(),
                ] else if (_analyticsError != null) ...[
                  const SizedBox(height: 14),
                  _buildErrorBanner(_analyticsError!),
                ],
                const SizedBox(height: 18),
                FadeSlideEntrance(
                  delay: const Duration(milliseconds: 50),
                  child: _buildMetricsOverview(context, isAuthenticated),
                ),
                const SizedBox(height: 22),
                FadeSlideEntrance(
                  delay: const Duration(milliseconds: 90),
                  child: ResponsiveSplitView(
                    primaryFlex: 7,
                    secondaryFlex: 5,
                    splitMinWidth: 940,
                    gap: 20,
                    primary: _buildPrimaryWorkspace(context),
                    secondary: _buildRightStatusSidebar(
                      context,
                      user: user,
                      isAuthenticated: isAuthenticated,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    UserModel? user,
    bool isAuthenticated,
  ) {
    final screen = ScreenSize.of(context);
    final displayName = user?.name ?? 'Recycler';
    final cityArea = [
      user?.area,
      user?.city,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');

    final bellButton = Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          tooltip: 'Household Notifications',
          onPressed: _openNotificationsDialog,
          icon: const Icon(Icons.notifications_outlined),
          color: AppColors.textPrimary,
          style: IconButton.styleFrom(
            backgroundColor: Colors.white,
            side: const BorderSide(color: AppColors.borderLight),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        if (_notificationCount > 0)
          Positioned(
            top: 4,
            right: 4,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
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
    );

    final avatarButton = Semantics(
      button: true,
      label: 'Account & Profile',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => widget.onSelectTab(3),
        child: Tooltip(
          message: 'Account & Profile',
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.2),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Icon(
              Icons.person_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
        ),
      ),
    );

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _getTimeGreeting(),
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: AppTypography.of(context).mainHeading,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        if (isAuthenticated)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.secondaryLight,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'Household',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).statusChip,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ),
                        if (cityArea.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.location_on_outlined,
                                size: 16,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                cityArea,
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).secondary,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Let's make a difference today 🌱",
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (screen == ScreenSize.desktop) ...[
                OutlinedButton.icon(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: () => widget.onSelectTab(1),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                  label: const Text('Scan Scrap'),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: () => _pushAndRefresh(const WasteListingsScreen()),
                  icon: const Icon(Icons.add_box_outlined, size: 17),
                  label: const Text('Post Listing'),
                ),
                const SizedBox(width: 10),
              ],
              bellButton,
              const SizedBox(width: 8),
              avatarButton,
            ],
          ),
          if (screen == ScreenSize.tablet) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: () => widget.onSelectTab(1),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                  label: const Text('Scan Scrap'),
                ),
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: () => _pushAndRefresh(const WasteListingsScreen()),
                  icon: const Icon(Icons.add_box_outlined, size: 17),
                  label: const Text('Post Listing'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGuestBanner() {
    return AppCard(
      backgroundColor: AppColors.secondaryLight.withValues(alpha: 0.55),
      borderSide: const BorderSide(color: AppColors.accent),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Guest Preview: Metrics stay at zero until you sign in with a Household account.',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: AdaptiveButtonStyles.inlineOutlined,
            onPressed: () => widget.onSelectTab(3),
            child: const Text('Account'),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return AppCard(
      backgroundColor: AppColors.errorContainer,
      borderSide: BorderSide(color: AppColors.error.withValues(alpha: 0.45)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: AppColors.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Unable to sync latest household stats: $message',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            style: AdaptiveButtonStyles.inlineOutlined,
            onPressed: _loadHouseholdData,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsOverview(BuildContext context, bool isAuthenticated) {
    final s = _analytics;
    final weightKg = s?.totalVerifiedWeightKg ?? 0.0;
    final co2Kg = s?.estimatedCo2SavedKg ?? 0.0;
    final completedPickups = s?.completedPickups ?? 0;
    final amountInr = s?.totalTransactionAmountInr ?? 0.0;
    final openListings = s?.openListings ?? _myListings.length;
    final scansCount = s?.totalVisionScans ?? 0;
    final passportsCount = s?.totalScrapDnaPassports ?? 0;
    final recyclersCount = s?.verifiedRecyclersCount ?? 0;

    final statusLabel = !isAuthenticated
        ? 'Sign In'
        : _isLoading
        ? 'Syncing...'
        : _analyticsError != null
        ? 'Offline'
        : 'Live Analytics';

    final ecoCard = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.eco_rounded,
                    color: AppColors.accent,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'My Eco Impact',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: AppTypography.of(context).cardHeading,
                      ),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: AppTypography.of(context).statusChip,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${weightKg.toStringAsFixed(1)} kg',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: AppTypography.of(context).kpiValue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      'Waste Recycled',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${co2Kg.toStringAsFixed(1)} kg',
                        style: TextStyle(
                          color: AppColors.accentOnPrimary,
                          fontSize: AppTypography.of(context).kpiValue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      'CO₂ Saved (Est.)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (s != null && s.co2MethodologyNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              s.co2MethodologyNote,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppTypography.of(context).caption,
                color: Colors.white.withValues(alpha: 0.88),
              ),
            ),
          ],
        ],
      ),
    );

    final secondaryCards = <Widget>[
      _HouseholdMetricCard(
        icon: Icons.local_shipping_outlined,
        iconColor: const Color(0xFF5E35B1),
        title: 'Completed Pickups',
        primaryValue: '$completedPickups',
        subtitle: 'INR ${amountInr.toStringAsFixed(2)} settled payouts',
        onTap: () => _pushAndRefresh(const PickupsScreen()),
      ),
      _HouseholdMetricCard(
        icon: Icons.inventory_2_outlined,
        iconColor: const Color(0xFF00796B),
        title: 'Open Scrap Listings',
        primaryValue: '$openListings active',
        subtitle:
            '${_pendingOffers.length} pending offers • ${_activePickups.length} active pickups',
        onTap: () => _pushAndRefresh(const WasteListingsScreen()),
      ),
      _HouseholdMetricCard(
        icon: Icons.qr_code_2_rounded,
        iconColor: AppColors.primary,
        title: 'Scans & Traceability',
        primaryValue: '$scansCount AI Scans',
        subtitle: '$passportsCount ScrapDNA • $recyclersCount recyclers',
        onTap: () => _pushAndRefresh(const ScrapDnaScreen()),
      ),
    ];

    final screen = ScreenSize.of(context);
    if (screen == ScreenSize.mobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ecoCard,
          const SizedBox(height: 12),
          ResponsiveGrid(
            mobileColumns: 1,
            tabletColumns: 2,
            desktopColumns: 3,
            spacing: 12,
            runSpacing: 12,
            children: secondaryCards,
          ),
        ],
      );
    }

    return ResponsiveGrid(
      mobileColumns: 1,
      tabletColumns: 2,
      desktopColumns: 4,
      spacing: 14,
      runSpacing: 14,
      children: [ecoCard, ...secondaryCards],
    );
  }

  Widget _buildPrimaryWorkspace(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Primary AI Scanner Spotlight
        AppCard(
          onTap: () => widget.onSelectTab(1),
          backgroundColor: AppColors.secondaryLight.withValues(alpha: 0.65),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.3),
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.camera_alt_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Identify Your Waste',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Scan an item to identify recyclable materials',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          style: AdaptiveButtonStyles.inlinePrimary,
                          onPressed: () => widget.onSelectTab(1),
                          icon: const Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 17,
                          ),
                          label: const Text('Scan Waste'),
                        ),
                        OutlinedButton.icon(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: () =>
                              _pushAndRefresh(const ValuationScreen()),
                          icon: const Icon(
                            Icons.currency_rupee_rounded,
                            size: 17,
                          ),
                          label: const Text('Estimate Price'),
                        ),
                        OutlinedButton.icon(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: () =>
                              _pushAndRefresh(const NegotiationScreen()),
                          icon: const Icon(Icons.trending_up_rounded, size: 17),
                          label: const Text('Smart Negotiation'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 2. Quick Actions Grid (Strictly Household-Relevant Services)
        Text(
          'Quick Actions',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        ResponsiveGrid(
          mobileColumns: 1,
          tabletColumns: 2,
          desktopColumns: 2,
          spacing: 12,
          runSpacing: 12,
          children: [
            _HouseholdActionTile(
              title: 'Waste Listings',
              description: 'Post scrap bundles, inspect offers & manage drafts',
              icon: Icons.inventory_2_outlined,
              color: const Color(0xFF00796B),
              badgeText: _myListings.isNotEmpty
                  ? '${_myListings.length} mine'
                  : null,
              onTap: () => _pushAndRefresh(const WasteListingsScreen()),
            ),
            _HouseholdActionTile(
              title: 'Pickups & Settlements',
              description:
                  'Track scheduled pickups, confirm handovers & view payouts',
              icon: Icons.local_shipping_outlined,
              color: const Color(0xFF5E35B1),
              badgeText: _activePickups.isNotEmpty
                  ? '${_activePickups.length} active'
                  : null,
              onTap: () => _pushAndRefresh(const PickupsScreen()),
            ),
            _HouseholdActionTile(
              title: 'Estimate Scrap Value',
              description: 'Know what your waste is worth',
              icon: Icons.currency_rupee_rounded,
              color: const Color(0xFFE65100),
              onTap: () => _pushAndRefresh(const ValuationScreen()),
            ),
            _HouseholdActionTile(
              title: 'Smart Negotiation',
              description: 'Compare buyer offers vs auctions transparently',
              icon: Icons.trending_up_rounded,
              color: const Color(0xFF00695C),
              onTap: () => _pushAndRefresh(const NegotiationScreen()),
            ),
            _HouseholdActionTile(
              title: 'Find Recyclers',
              description: 'Connect with recycling partners',
              icon: Icons.location_on_rounded,
              color: const Color(0xFF1976D2),
              badgeText:
                  _analytics != null && _analytics!.verifiedRecyclersCount > 0
                  ? '${_analytics!.verifiedRecyclersCount} verified'
                  : null,
              onTap: () => widget.onSelectTab(2),
            ),
            _HouseholdActionTile(
              title: 'Scrap Auctions',
              description:
                  'Create sealed-bid auctions & compare recycler offers',
              icon: Icons.gavel_rounded,
              color: const Color(0xFF2E7D32),
              onTap: () => _pushAndRefresh(const AuctionsScreen()),
            ),
            _HouseholdActionTile(
              title: 'ScrapDNA Passport',
              description:
                  'Verify digital material passports & recycling journey',
              icon: Icons.qr_code_2_rounded,
              color: const Color(0xFF00838F),
              onTap: () => _pushAndRefresh(const ScrapDnaScreen()),
            ),
            _HouseholdActionTile(
              title: 'Recycling History & Impact',
              description: 'Chronological activity, verified weights, payouts & ScrapDNA',
              icon: Icons.timeline_rounded,
              color: const Color(0xFF1B5E20),
              onTap: () => _pushAndRefresh(const HouseholdHistoryScreen()),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRightStatusSidebar(
    BuildContext context, {
    required UserModel? user,
    required bool isAuthenticated,
  }) {
    final activities = _analytics?.recentActivities ?? const [];
    final pendingOffers = _pendingOffers;
    final activePickups = _activePickups;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Live Pickups & Pending Offers Queue
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pickups & Collector Offers',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _pushAndRefresh(const PickupsScreen()),
                    child: const Text('View All'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (!isAuthenticated)
                Text(
                  'Sign in to track live pickup requests and collector offers.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                )
              else if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: SkeletonCardList(itemCount: 2, cardHeight: 68),
                )
              else if (pendingOffers.isEmpty && activePickups.isEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No active pickups or pending collector offers right now.',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: AdaptiveButtonStyles.inlineOutlined,
                      onPressed: () =>
                          _pushAndRefresh(const WasteListingsScreen()),
                      icon: const Icon(Icons.add_circle_outline, size: 17),
                      label: const Text('Create Scrap Listing'),
                    ),
                  ],
                )
              else ...[
                ...pendingOffers
                    .take(3)
                    .map(
                      (o) => _ClickableFeedRow(
                        icon: Icons.local_offer_outlined,
                        iconColor: AppColors.warning,
                        title: o.listingTitle ?? 'Pending Offer',
                        subtitle:
                            '${o.kabadiwalaName ?? 'Collector'} • INR ${o.offeredRatePerKg.toStringAsFixed(2)}/kg',
                        onTap: () =>
                            _pushAndRefresh(const WasteListingsScreen()),
                      ),
                    ),
                ...activePickups
                    .take(3)
                    .map(
                      (p) => _ClickableFeedRow(
                        icon: Icons.local_shipping_outlined,
                        iconColor: AppColors.primary,
                        title:
                            p.listingTitle ??
                            'Pickup #${p.id.substring(0, p.id.length > 6 ? 6 : p.id.length)}',
                        subtitle: 'Status: ${p.status.toUpperCase()}',
                        onTap: () => _pushAndRefresh(const PickupsScreen()),
                      ),
                    ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Recent Activity & Settlement History
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    'Recent Activity',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).cardHeading,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      isAuthenticated ? 'Database' : 'Sign In Required',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).statusChip,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () =>
                        _pushAndRefresh(const HouseholdHistoryScreen()),
                    child: const Text('Full History'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!isAuthenticated)
                Text(
                  'No recorded recycling activity yet. Sign in to view persisted listings and verified settlements.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                )
              else if (activities.isEmpty)
                Text(
                  'No recorded recycling activity yet. Post a scrap listing or complete a pickup to track impact.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                )
              else
                ...activities.map(
                  (activity) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _pushAndRefresh(
                          activity.kind == 'transaction'
                              ? const PickupsScreen()
                              : const WasteListingsScreen(),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.borderLight),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                activity.kind == 'transaction'
                                    ? Icons.payments_outlined
                                    : Icons.inventory_2_outlined,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      activity.weightKg != null
                                          ? '${activity.title} (${activity.weightKg!.toStringAsFixed(1)} kg)'
                                          : activity.title,
                                      style: TextStyle(
                                        fontSize: AppTypography.of(context).body,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'Status: ${activity.status}',
                                      style: TextStyle(
                                        fontSize: AppTypography.of(context)
                                            .secondary,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (activity.amountInr != null) ...[
                                Text(
                                  'INR ${activity.amountInr!.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(context)
                                        .secondary,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Household Account & Preferences Summary
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Household Account',
                style: TextStyle(
                  fontSize: AppTypography.of(context).cardHeading,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                user != null
                    ? '${user.name} • ${(user.email != null && user.email!.isNotEmpty) ? user.email! : (user.phone ?? 'No contact')}'
                    : 'Not signed in',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => widget.onSelectTab(3),
                icon: const Icon(Icons.manage_accounts_outlined, size: 17),
                label: const Text('Manage Account & Profile'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ClickableFeedRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ClickableFeedRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTypography.of(context).body,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _HouseholdMetricCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String primaryValue;
  final String subtitle;
  final VoidCallback onTap;

  const _HouseholdMetricCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.primaryValue,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              primaryValue,
              style: TextStyle(
                fontSize: AppTypography.of(context).kpiValue,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _HouseholdActionTile extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final String? badgeText;
  final VoidCallback onTap;

  const _HouseholdActionTile({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    this.badgeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).body,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (badgeText != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          badgeText!,
                          style: TextStyle(
                            fontSize: AppTypography.of(context).statusChip,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textTertiary,
            size: 20,
          ),
        ],
      ),
    );
  }
}
