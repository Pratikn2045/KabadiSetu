import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../models/route_trip_models.dart';
import '../../models/user_model.dart';
import '../../models/worker_welfare_models.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/route_trip_service.dart';
import '../../services/worker_welfare_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/notifications/notification_badge_button.dart';
import '../../widgets/responsive_layout.dart';
import '../admin/admin_dashboard_screen.dart';
import '../admin/admin_payments_screen.dart';
import '../auctions/auctions_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../onboarding/role_onboarding_screen.dart';
import '../collector_business/collector_business_screen.dart';
import '../collector_pooling/collector_pooling_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../pickups/pickups_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';
import '../valuation/valuation_screen.dart';
import '../worker_welfare/worker_hub_screen.dart';

/// Responsive, live-data-driven Admin Overview Dashboard inside [HomeScreen].
///
/// Surfaces real SQL ecosystem analytics, user & recycler verification queues,
/// worker welfare analytics, recent audit events, and quick launchers to the
/// full 8-tab [AdminDashboardScreen] and all 7 platform differentiators.
class AdminDashboardView extends StatefulWidget {
  final ValueChanged<int> onSelectTab;

  const AdminDashboardView({super.key, required this.onSelectTab});

  @override
  State<AdminDashboardView> createState() => _AdminDashboardViewState();
}

class _AdminDashboardViewState extends State<AdminDashboardView> {
  AnalyticsSummaryModel? _overview;
  List<UserModel> _users = const [];
  List<RecyclerProfileModel> _recyclers = const [];
  List<WasteListingModel> _listings = const [];
  List<AuditLogModel> _auditLogs = const [];
  ProgrammeAnalyticsModel? _programmeStats;
  AdminTripsOverviewModel? _tripsOverview;

  bool _isLoading = false;
  String? _loadError;
  final Set<String> _verifyingRecyclerIds = <String>{};

  @override
  void initState() {
    super.initState();
    final user = AuthService.instance.currentUser;
    if (user != null && user.role == UserRole.admin) {
      _loadAdminOverview();
    }
  }

  Future<void> _loadAdminOverview() async {
    final user = AuthService.instance.currentUser;
    if (user == null || user.role != UserRole.admin) return;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    String? analyticsError;
    final overviewFuture = EcosystemService.instance
        .fetchAnalyticsSummary()
        .then<AnalyticsSummaryModel?>((v) => v)
        .catchError((Object e) {
          analyticsError = e is EcosystemException
              ? e.message
              : 'Unable to load platform analytics right now.';
          return null;
        });

    final usersFuture = EcosystemService.instance.fetchAdminUsers().catchError(
      (_) => <UserModel>[],
    );
    final recyclersFuture = EcosystemService.instance
        .fetchRecyclers()
        .catchError((_) => <RecyclerProfileModel>[]);
    final listingsFuture = EcosystemService.instance
        .fetchAdminListings()
        .catchError((_) => <WasteListingModel>[]);
    final logsFuture = EcosystemService.instance
        .fetchAdminAuditLogs()
        .catchError((_) => <AuditLogModel>[]);
    final progFuture = WorkerWelfareService.instance
        .fetchAdminAnalytics()
        .then<ProgrammeAnalyticsModel?>((v) => v)
        .catchError((_) => null);
    final tripsFuture = RouteTripService.instance
        .fetchAdminTripsOverview()
        .then<AdminTripsOverviewModel?>((v) => v)
        .catchError((_) => null);

    final results = await Future.wait<dynamic>([
      overviewFuture,
      usersFuture,
      recyclersFuture,
      listingsFuture,
      logsFuture,
      progFuture,
      tripsFuture,
    ]);

    if (!mounted) return;
    setState(() {
      _overview = results[0] as AnalyticsSummaryModel?;
      _users = results[1] as List<UserModel>;
      _recyclers = results[2] as List<RecyclerProfileModel>;
      _listings = results[3] as List<WasteListingModel>;
      _auditLogs = results[4] as List<AuditLogModel>;
      _programmeStats = results[5] as ProgrammeAnalyticsModel?;
      _tripsOverview = results[6] as AdminTripsOverviewModel?;
      _loadError = analyticsError;
      _isLoading = false;
    });
  }

  Future<void> _pushAndRefresh(Widget screen) async {
    await Navigator.of(context).push(PageTransitions.slideFadeRoute(screen));
    if (mounted) {
      _loadAdminOverview();
    }
  }

  Future<void> _verifyRecyclerQuick(RecyclerProfileModel recycler) async {
    if (_verifyingRecyclerIds.contains(recycler.id)) return;
    setState(() => _verifyingRecyclerIds.add(recycler.id));
    try {
      await EcosystemService.instance.verifyRecycler(
        recyclerId: recycler.id,
        isVerified: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${recycler.facilityName} marked verified.'),
          backgroundColor: AppColors.primary,
        ),
      );
      await _loadAdminOverview();
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) {
        setState(() => _verifyingRecyclerIds.remove(recycler.id));
      }
    }
  }

  List<RecyclerProfileModel> get _pendingRecyclers =>
      _recyclers.where((r) => !r.isVerified).toList();

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth > 1024;
    final isTablet = screenWidth > 600 && screenWidth <= 1024;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _loadAdminOverview,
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
                child: _buildHeader(userName: user?.name ?? 'Admin'),
              ),
              if (_loadError != null && _overview == null) ...[
                const SizedBox(height: 12),
                _buildErrorBanner(_loadError!),
              ],
              if (_isLoading && _overview == null && _users.isEmpty) ...[
                const SizedBox(height: 12),
                const ClipRRect(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                  child: LinearProgressIndicator(minHeight: 3),
                ),
                const SizedBox(height: 12),
                const SkeletonCardList(itemCount: 3, cardHeight: 96),
              ] else ...[
                const SizedBox(height: 14),
                FadeSlideEntrance(
                  delay: const Duration(milliseconds: 40),
                  child: _buildGovernanceBanner(),
                ),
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
                              _buildModulesGrid(columns: 2),
                              const SizedBox(height: 16),
                              _buildProgrammeSnapshotCard(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildPendingRecyclersCard(),
                              const SizedBox(height: 16),
                              _buildActiveTripsCard(),
                              const SizedBox(height: 16),
                              _buildAuditFeedCard(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  _buildPendingRecyclersCard(),
                  const SizedBox(height: 16),
                  _buildModulesGrid(columns: isTablet ? 2 : 1),
                  const SizedBox(height: 16),
                  _buildProgrammeSnapshotCard(),
                  const SizedBox(height: 16),
                  _buildActiveTripsCard(),
                  const SizedBox(height: 16),
                  _buildAuditFeedCard(),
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
              'Admin Command Center • $userName',
              style: TextStyle(
                fontSize: AppTypography.of(context).mainHeading,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Platform Governance, Verification Queues, Pricing & Audit Compliance',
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
            ElevatedButton.icon(
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: () => _pushAndRefresh(const AdminDashboardScreen()),
              icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
              label: const Text('Open Governance Workspace'),
            ),
            const NotificationBadgeButton(tooltip: 'Admin Notifications'),
            IconButton.outlined(
              tooltip: 'Refresh Admin Overview',
              onPressed: _isLoading ? null : _loadAdminOverview,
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
            onPressed: _isLoading ? null : _loadAdminOverview,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildGovernanceBanner() {
    final pendingCount = _pendingRecyclers.length;
    return AppCard(
      backgroundColor: const Color(0xFFB71C1C).withValues(alpha: 0.06),
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shield_outlined, color: Color(0xFFB71C1C), size: 24),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pendingCount > 0
                          ? '$pendingCount Recycler Facility Awaiting Verification'
                          : 'Ecosystem Governance & 8-Tab Console Ready',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppTypography.of(context).body,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Manage users, verify recyclers, publish verified material rates, moderate listings, and audit logs.',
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
          OutlinedButton(
            style: AdaptiveButtonStyles.inlineOutlined,
            onPressed: () => _pushAndRefresh(const AdminDashboardScreen()),
            child: const Text('Manage All Tabs'),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSection({required double screenWidth}) {
    final ov = _overview;
    final kpis = [
      _AdminKpi(
        label: 'Verified Recycled Weight',
        value: ov != null
            ? '${ov.totalVerifiedWeightKg.toStringAsFixed(1)} kg'
            : '—',
        subtitle: ov != null
            ? '${ov.completedPickups} completed pickup(s)'
            : 'Global SQL analytics',
        icon: Icons.scale_outlined,
        color: AppColors.primary,
        onTap: () => _pushAndRefresh(const AdminDashboardScreen()),
      ),
      _AdminKpi(
        label: 'Users & Recyclers',
        value: '${_users.length} users',
        subtitle:
            '${ov?.verifiedRecyclersCount ?? _recyclers.where((r) => r.isVerified).length} verified • ${_pendingRecyclers.length} pending',
        icon: Icons.people_outline_rounded,
        color: const Color(0xFF1565C0),
        onTap: () => _pushAndRefresh(const AdminDashboardScreen()),
      ),
      _AdminKpi(
        label: 'Platform Listings',
        value: ov != null ? '${ov.totalListings}' : '${_listings.length}',
        subtitle: ov != null
            ? '${ov.openListings} open • ${ov.totalScrapDnaPassports} ScrapDNA'
            : 'Active marketplace listings',
        icon: Icons.inventory_2_outlined,
        color: const Color(0xFF00695C),
        onTap: () => _pushAndRefresh(const WasteListingsScreen()),
      ),
      _AdminKpi(
        label: 'Settled Volume',
        value: ov != null
            ? '₹${ov.totalTransactionAmountInr.toStringAsFixed(0)}'
            : '—',
        subtitle: '${_auditLogs.length} audit log entries',
        icon: Icons.currency_rupee_rounded,
        color: const Color(0xFF1B5E20),
        onTap: () => _pushAndRefresh(const AdminDashboardScreen()),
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

  Widget _buildModulesGrid({required int columns}) {
    final modules = [
      _AdminModuleItem(
        title: 'Admin Governance Console',
        subtitle: 'Users, role policies, recycler verification, rates, moderation & logs',
        icon: Icons.admin_panel_settings_outlined,
        color: const Color(0xFFB71C1C),
        onTap: () => _pushAndRefresh(const AdminDashboardScreen()),
      ),
      _AdminModuleItem(
        title: 'Scrap Auctions',
        subtitle:
            'Oversee individual and collective sealed-bid auctions & awards',
        icon: Icons.gavel_rounded,
        color: const Color(0xFFE65100),
        onTap: () => _pushAndRefresh(const AuctionsScreen()),
      ),
      _AdminModuleItem(
        title: 'ScrapDNA Passports',
        subtitle: 'Audit provenance custody history, verify integrity & issue certifications',
        icon: Icons.verified_user_outlined,
        color: const Color(0xFF00838F),
        onTap: () => _pushAndRefresh(const ScrapDnaScreen()),
      ),
      _AdminModuleItem(
        title: 'Collective Scrap Pooling',
        subtitle:
            'Inspect collector cooperatives, pooled inventory lots & matches',
        icon: Icons.workspaces_outline,
        color: const Color(0xFF00695C),
        onTap: () => _pushAndRefresh(const CollectorPoolingScreen()),
      ),
      _AdminModuleItem(
        title: 'Collector Business Hub',
        subtitle: 'Inspect collector business operations, lots & sync health',
        icon: Icons.account_balance_wallet_outlined,
        color: const Color(0xFF1B5E20),
        onTap: () => _pushAndRefresh(const CollectorBusinessScreen()),
      ),
      _AdminModuleItem(
        title: 'Worker Training & Welfare',
        subtitle: 'Training curriculum, worker safety incidents & welfare support tracking',
        icon: Icons.health_and_safety_outlined,
        color: const Color(0xFF2E7D32),
        onTap: () => _pushAndRefresh(const WorkerHubScreen()),
      ),
      _AdminModuleItem(
        title: 'Pickups & Valuation Rates',
        subtitle: 'Monitor platform pickups and verified material pricing',
        icon: Icons.local_shipping_outlined,
        color: AppColors.primary,
        onTap: () => _pushAndRefresh(const PickupsScreen()),
      ),
      _AdminModuleItem(
        title: 'Net-Return & Negotiation',
        subtitle: 'Test negotiation fairness engine & valuation benchmarks',
        icon: Icons.trending_up_outlined,
        color: const Color(0xFF1565C0),
        onTap: () => _pushAndRefresh(const NegotiationScreen()),
      ),
      _AdminModuleItem(
        title: 'Material Valuation',
        subtitle: 'Verify published indicative scrap pricing across grades',
        icon: Icons.calculate_outlined,
        color: const Color(0xFF558B2F),
        onTap: () => _pushAndRefresh(const ValuationScreen()),
      ),
      _AdminModuleItem(
        title: 'Payments & Digital Receipts',
        subtitle: 'Search orders, pending/failed settlements & audit-logged refunds',
        icon: Icons.payments_outlined,
        color: AppColors.primaryDark,
        onTap: () => _pushAndRefresh(const AdminPaymentsScreen()),
      ),
      _AdminModuleItem(
        title: 'Complaint & Dispute Resolution',
        subtitle: 'Triage dispute queues, inspect evidence, internal notes & decisions',
        icon: Icons.report_problem_outlined,
        color: AppColors.error,
        onTap: () => _pushAndRefresh(const DisputeCentreScreen()),
      ),
      _AdminModuleItem(
        title: 'Admin Governance Walkthrough',
        subtitle: 'Review role-specific platform oversight & audit checklist',
        icon: Icons.checklist_rtl_rounded,
        color: const Color(0xFF2E7D32),
        onTap: () => _pushAndRefresh(const RoleOnboardingScreen()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ecosystem Modules & Governance',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        ResponsiveGrid(
          mobileColumns: 1,
          tabletColumns: columns,
          desktopColumns: columns,
          spacing: 12,
          runSpacing: 12,
          children: modules
              .map(
                (m) => AppCard(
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
                                fontSize: AppTypography.of(context).secondary,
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
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _buildProgrammeSnapshotCard() {
    final prog = _programmeStats;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.health_and_safety_outlined,
                color: Color(0xFF2E7D32),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Informal Worker Programme Snapshot',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const AdminDashboardScreen()),
                child: const Text('Open Tab'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (prog == null)
            Text(
              'Open Worker Programme tab in Admin Governance Workspace to manage training modules, safety incidents, and verified welfare schemes.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _MiniStatChip(
                  label: 'Enrolled Workers',
                  value: '${prog.enrolledWorkersCount}',
                ),
                _MiniStatChip(
                  label: 'Safety Trained',
                  value: '${prog.safetyTrainedWorkers}',
                ),
                _MiniStatChip(
                  label: 'Certificates',
                  value: '${prog.certificatesIssued}',
                ),
                _MiniStatChip(
                  label: 'Reported Incidents',
                  value: '${prog.reportedIncidentsCount}',
                ),
                _MiniStatChip(
                  label: 'Verified Schemes',
                  value: '${prog.verifiedActiveSchemesCount}',
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPendingRecyclersCard() {
    final pending = _pendingRecyclers;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_outlined, color: Color(0xFF1565C0)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recycler Verification Queue (${pending.length})',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const AdminDashboardScreen()),
                child: const Text('All Recyclers'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (pending.isEmpty)
            Text(
              'All ${_recyclers.length} registered recycler facility profile(s) are currently verified.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ...pending
                .take(4)
                .map(
                  (r) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.facilityName,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: AppTypography.of(context).body,
                                ),
                              ),
                              Text(
                                '${r.city ?? 'City unset'}${r.acceptedCategories.isNotEmpty ? ' • ${r.acceptedCategories.join(', ')}' : ''}',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: AppTypography.of(context).secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: AdaptiveButtonStyles.inlinePrimary,
                          onPressed: _verifyingRecyclerIds.contains(r.id)
                              ? null
                              : () => _verifyRecyclerQuick(r),
                          child: Text(
                            _verifyingRecyclerIds.contains(r.id)
                                ? 'Verifying...'
                                : 'Verify',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildAuditFeedCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.security_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recent Security & Governance Audits',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppTypography.of(context).cardHeading,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _pushAndRefresh(const AdminDashboardScreen()),
                child: const Text('View Logs'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_auditLogs.isEmpty)
            Text(
              'No recent governance audit events returned.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else
            ..._auditLogs
                .take(5)
                .map(
                  (log) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.history_rounded,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                log.action,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: AppTypography.of(context).body,
                                ),
                              ),
                              Text(
                                '${log.resourceType}${log.detail != null && log.detail!.isNotEmpty ? ' • ${log.detail}' : ''}',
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
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildActiveTripsCard() {
    final trips = _tripsOverview;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.route_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Active Collector Trips',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    _pushAndRefresh(const AdminDashboardScreen()),
                child: const Text('Pickups Tab'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (trips == null)
            Text(
              'Operational trip telemetry unavailable right now.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _MiniStatChip(
                  label: 'Active',
                  value: '${trips.activeTripCount}',
                ),
                _MiniStatChip(
                  label: 'Paused',
                  value: '${trips.pausedTripCount}',
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (trips.trips.isEmpty)
              Text(
                'No active or paused collector trips right now.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppTypography.of(context).secondary,
                ),
              )
            else
              ...trips.trips.take(4).map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        size: 16,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${t.collectorName} • ${t.routeTitle ?? 'Daily Route'} '
                          '(${t.completedStops}/${t.totalStops} stops • ${t.status.toUpperCase()})',
                          style: TextStyle(
                            fontSize: AppTypography.of(context).secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _AdminKpi {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _AdminKpi({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class _AdminModuleItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _AdminModuleItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

class _MiniStatChip extends StatelessWidget {
  final String label;
  final String value;

  const _MiniStatChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: AppTypography.of(context).statusChip,
          color: AppColors.primary,
        ),
      ),
    );
  }
}
