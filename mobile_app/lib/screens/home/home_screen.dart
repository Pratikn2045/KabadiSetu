import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/user_model.dart';
import '../../providers/notification_provider.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/app_card.dart';
import '../../widgets/floating_kabadi_ai.dart';
import '../../widgets/notifications/notification_badge_button.dart';
import '../../widgets/responsive_layout.dart';
import '../admin/admin_dashboard_screen.dart';
import '../auctions/auctions_screen.dart';
import '../collector_business/collector_business_screen.dart';
import '../collector_pooling/collector_pooling_screen.dart';
import '../collector_routes/collector_route_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../onboarding/role_onboarding_screen.dart';
import '../pickups/pickups_screen.dart';
import '../profile/profile_screen.dart';
import '../recyclers/recyclers_screen.dart';
import '../scan/scan_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';
import '../valuation/valuation_screen.dart';
import '../worker_welfare/worker_hub_screen.dart';
import 'admin_dashboard_view.dart';
import 'collector_dashboard_view.dart';
import 'household_dashboard_view.dart';
import 'recycler_dashboard_view.dart';
import 'household_history_screen.dart';

/// Main Dashboard container with Material 3 Bottom Navigation.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    NotificationProvider.instance.bindToAuthSession();
  }

  void switchTab(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  static const List<AdaptiveNavDestination> _destinations = [
    AdaptiveNavDestination(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    AdaptiveNavDestination(
      label: 'Scan',
      icon: Icons.camera_alt_outlined,
      selectedIcon: Icons.camera_alt_rounded,
    ),
    AdaptiveNavDestination(
      label: 'Recyclers',
      icon: Icons.storefront_outlined,
      selectedIcon: Icons.storefront_rounded,
    ),
    AdaptiveNavDestination(
      label: 'Profile',
      icon: Icons.person_outline,
      selectedIcon: Icons.person_rounded,
    ),
  ];

  static const List<String> _titles = [
    'Dashboard',
    'AI Waste Scanner',
    'Verified Recyclers',
    'My Profile',
  ];

  List<AdaptiveWorkspaceShortcut> _buildShortcuts(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final shortcuts = <AdaptiveWorkspaceShortcut>[
      AdaptiveWorkspaceShortcut(
        label: 'Scrap Auctions',
        icon: Icons.gavel_rounded,
        color: const Color(0xFF2E7D32),
        onTap: () =>
            Navigator.of(context)
                .push(PageTransitions.slideFadeRoute(const AuctionsScreen())),
      ),
      AdaptiveWorkspaceShortcut(
        label: 'Waste Listings',
        icon: Icons.inventory_2_outlined,
        color: const Color(0xFF00796B),
        onTap: () => Navigator.of(context)
            .push(PageTransitions.slideFadeRoute(const WasteListingsScreen())),
      ),
      AdaptiveWorkspaceShortcut(
        label: 'Pickups & Settlements',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF5E35B1),
        onTap: () =>
            Navigator.of(context)
                .push(PageTransitions.slideFadeRoute(const PickupsScreen())),
      ),
      if (user == null || user.role == UserRole.household)
        AdaptiveWorkspaceShortcut(
          label: 'Recycling History',
          icon: Icons.timeline_rounded,
          color: const Color(0xFF1B5E20),
          onTap: () => Navigator.of(context).push(
            PageTransitions.slideFadeRoute(const HouseholdHistoryScreen()),
          ),
        ),
      AdaptiveWorkspaceShortcut(
        label: 'ScrapDNA Passport',
        icon: Icons.qr_code_2_rounded,
        color: const Color(0xFF00838F),
        onTap: () =>
            Navigator.of(context)
                .push(PageTransitions.slideFadeRoute(const ScrapDnaScreen())),
      ),
      AdaptiveWorkspaceShortcut(
        label: 'Estimate Price',
        icon: Icons.currency_rupee_rounded,
        color: const Color(0xFFE65100),
        onTap: () =>
            Navigator.of(context)
                .push(PageTransitions.slideFadeRoute(const ValuationScreen())),
      ),
      AdaptiveWorkspaceShortcut(
        label: 'Smart Negotiation',
        icon: Icons.trending_up_rounded,
        color: const Color(0xFF00695C),
        onTap: () => Navigator.of(context)
            .push(PageTransitions.slideFadeRoute(const NegotiationScreen())),
      ),
      AdaptiveWorkspaceShortcut(
        label: 'Dispute Centre',
        icon: Icons.report_problem_outlined,
        color: AppColors.error,
        onTap: () => Navigator.of(context)
            .push(PageTransitions.slideFadeRoute(const DisputeCentreScreen())),
      ),
      if (user != null && !user.isGuest)
        AdaptiveWorkspaceShortcut(
          label: 'Role Walkthrough',
          icon: Icons.checklist_rtl_rounded,
          color: const Color(0xFF2E7D32),
          onTap: () => Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const RoleOnboardingScreen())),
        ),
    ];

    if (user?.role == UserRole.kabadiwala) {
      shortcuts.add(
        AdaptiveWorkspaceShortcut(
          label: 'Route Planner & Active Trip',
          icon: Icons.route_outlined,
          color: AppColors.primaryDark,
          onTap: () => Navigator.of(context).push(
            PageTransitions.slideFadeRoute(const CollectorRouteScreen()),
          ),
        ),
      );
    }

    if (user?.role == UserRole.kabadiwala || user?.role == UserRole.admin) {
      shortcuts.addAll([
        AdaptiveWorkspaceShortcut(
          label: 'Collector Business Hub',
          icon: Icons.account_balance_wallet_outlined,
          color: const Color(0xFF1B5E20),
          onTap: () => Navigator.of(context).push(
            PageTransitions.slideFadeRoute(const CollectorBusinessScreen()),
          ),
        ),
        AdaptiveWorkspaceShortcut(
          label: 'Collective Scrap Pooling',
          icon: Icons.workspaces_outline,
          color: const Color(0xFF00695C),
          onTap: () => Navigator.of(context).push(
            PageTransitions.slideFadeRoute(const CollectorPoolingScreen()),
          ),
        ),
        AdaptiveWorkspaceShortcut(
          label: 'Worker Training & Welfare',
          icon: Icons.health_and_safety_outlined,
          color: const Color(0xFF2E7D32),
          onTap: () => Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const WorkerHubScreen())),
        ),
      ]);
    }

    if (user?.role == UserRole.recycler) {
      shortcuts.add(
        AdaptiveWorkspaceShortcut(
          label: 'Safety & Training Resources',
          icon: Icons.health_and_safety_outlined,
          color: const Color(0xFF2E7D32),
          onTap: () => Navigator.of(context).push(
            PageTransitions.slideFadeRoute(
              const WorkerHubScreen(initialTab: 1),
            ),
          ),
        ),
      );
    }

    if (user?.role == UserRole.admin) {
      shortcuts.add(
        AdaptiveWorkspaceShortcut(
          label: 'Admin Workspace',
          icon: Icons.admin_panel_settings_outlined,
          color: const Color(0xFFB71C1C),
          onTap: () => Navigator.of(
            context,
          ).push(PageTransitions.slideFadeRoute(const AdminDashboardScreen())),
        ),
      );
    }

    return shortcuts;
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final pages = [
      _HomeDashboardTab(onSelectTab: switchTab),
      ScanScreen(
        embeddedInShell: true,
        isActiveTab: _currentIndex == 1,
      ),
      const RecyclersScreen(embeddedInShell: true),
      const ProfileScreen(embeddedInShell: true),
    ];

    return AdaptiveAppShell(
      destinations: _destinations,
      selectedIndex: _currentIndex,
      onDestinationSelected: switchTab,
      currentTitle: _titles[_currentIndex],
      userName: user?.name,
      userRoleLabel: user?.role.displayLabel,
      shortcuts: _buildShortcuts(context),
      floatingOverlay: const FloatingKabadiAiLauncher(),
      body: IndexedStack(index: _currentIndex, children: pages),
    );
  }
}

/// The main dashboard view featuring live DB analytics, AI scanner CTA, quick actions, and real activity.
class _HomeDashboardTab extends StatefulWidget {
  final ValueChanged<int> onSelectTab;

  const _HomeDashboardTab({required this.onSelectTab});

  @override
  State<_HomeDashboardTab> createState() => _HomeDashboardTabState();
}

class _HomeDashboardTabState extends State<_HomeDashboardTab> {
  AnalyticsSummaryModel? _analytics;
  bool _isLoadingAnalytics = false;
  String? _analyticsError;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadAnalytics();
    }
  }

  Future<void> _loadAnalytics() async {
    if (!AuthService.instance.isAuthenticated) return;
    setState(() {
      _isLoadingAnalytics = true;
      _analyticsError = null;
    });
    try {
      final summary = await EcosystemService.instance.fetchAnalyticsSummary();
      if (!mounted) return;
      setState(() {
        _analytics = summary;
        _isLoadingAnalytics = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _analyticsError = e.message;
        _isLoadingAnalytics = false;
      });
    }
  }

  String _getTimeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning!';
    } else if (hour < 17) {
      return 'Good afternoon!';
    } else {
      return 'Good evening!';
    }
  }

  ValueChanged<int> get onSelectTab => widget.onSelectTab;

  @override
  Widget build(BuildContext context) {
    final currentUser = AuthService.instance.currentUser;
    if (currentUser == null || currentUser.role == UserRole.household) {
      return HouseholdDashboardView(onSelectTab: onSelectTab);
    }
    if (currentUser.role == UserRole.kabadiwala) {
      return CollectorDashboardView(onSelectTab: onSelectTab);
    }
    if (currentUser.role == UserRole.recycler) {
      return RecyclerDashboardView(onSelectTab: onSelectTab);
    }
    if (currentUser.role == UserRole.admin) {
      return AdminDashboardView(onSelectTab: onSelectTab);
    }
    final isAuthenticated = AuthService.instance.isAuthenticated;

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _loadAnalytics,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: ResponsivePageContainer(
            desktopMaxWidth: 1320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTopHeader(context),
                const SizedBox(height: 20),
                ResponsiveSplitView(
                  primaryFlex: 3,
                  secondaryFlex: 2,
                  splitMinWidth: 880,
                  primary: _buildImpactCard(
                    context,
                    isAuthenticated: isAuthenticated,
                  ),
                  secondary: _buildPrimaryScannerAction(context),
                ),
                const SizedBox(height: 24),
                _buildQuickActionsSection(context),
                const SizedBox(height: 26),
                _buildRecentActivitySection(isAuthenticated: isAuthenticated),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 1. TOP HEADER WIDGET
  Widget _buildTopHeader(BuildContext context) {
    final activeUser = AuthService.instance.currentUser;
    final displayName = activeUser?.name ?? 'Recycler';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTypography.of(context).mainHeading,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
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
        Row(
          children: [
            const NotificationBadgeButton(outlined: false),
            const SizedBox(width: 8),

            // Profile / Avatar Action Button
            GestureDetector(
              onTap: () => onSelectTab(3), // Navigate to Profile tab
              child: Container(
                width: 44,
                height: 44,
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
          ],
        ),
      ],
    );
  }

  /// 2. IMPACT DASHBOARD CARD (Live Analytics / Zeroed Honest Fallback)
  Widget _buildImpactCard(
    BuildContext context, {
    required bool isAuthenticated,
  }) {
    final weightKg = _analytics?.totalVerifiedWeightKg ?? 0.0;
    final co2Kg = _analytics?.estimatedCo2SavedKg ?? 0.0;
    final completedPickups = _analytics?.completedPickups ?? 0;
    final statusBadge = !isAuthenticated
        ? 'Sign In'
        : _isLoadingAnalytics
        ? 'Syncing...'
        : _analyticsError != null
        ? 'Offline'
        : 'Live Analytics';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.26),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.eco_rounded,
                        size: 16,
                        color: AppColors.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'My Eco Impact',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).cardHeading,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  statusBadge,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).statusChip,
                    fontWeight: FontWeight.w500,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _buildMetricItem(
                  icon: Icons.recycling_rounded,
                  value: '${weightKg.toStringAsFixed(1)} kg',
                  label: 'Waste Recycled',
                  iconColor: AppColors.accent,
                ),
              ),
              _buildMetricDivider(),
              Expanded(
                child: _buildMetricItem(
                  icon: Icons.cloud_done_rounded,
                  value: '${co2Kg.toStringAsFixed(1)} kg',
                  label: 'CO₂ Saved (Est.)',
                  iconColor: Colors.white,
                ),
              ),
              _buildMetricDivider(),
              Expanded(
                child: _buildMetricItem(
                  icon: Icons.local_shipping_rounded,
                  value: '$completedPickups',
                  label: 'Completed Pickups',
                  iconColor: AppColors.accent,
                ),
              ),
            ],
          ),
          if (_analytics != null &&
              _analytics!.co2MethodologyNote.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _analytics!.co2MethodologyNote,
              style: TextStyle(
                fontSize: AppTypography.of(context).caption,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
          ] else if (_analyticsError != null) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _loadAnalytics,
              icon: const Icon(
                Icons.refresh_rounded,
                color: Colors.white,
                size: 16,
              ),
              label: Text(
                'Retry analytics sync ($_analyticsError)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: AppTypography.of(context).caption,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricItem({
    required IconData icon,
    required String value,
    required String label,
    required Color iconColor,
  }) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: iconColor),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: AppTypography.of(context).kpiValue,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: -0.2,
            ),
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              fontWeight: FontWeight.w400,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricDivider() {
    return Container(
      width: 1,
      height: 48,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: Colors.white.withValues(alpha: 0.2),
    );
  }

  /// 3. PRIMARY ACTION – AI WASTE SCANNER
  Widget _buildPrimaryScannerAction(BuildContext context) {
    return AppCard(
      onTap: () => onSelectTab(1), // Switch to Scan tab
      backgroundColor: AppColors.secondaryLight.withValues(alpha: 0.6),
      borderSide: const BorderSide(color: AppColors.accent, width: 1.2),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          // Prominent Scanner Badge Icon
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.22),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Stack(
              alignment: Alignment.center,
              children: [
                Icon(Icons.camera_alt_rounded, color: Colors.white, size: 28),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Icon(
                    Icons.auto_awesome,
                    color: AppColors.accent,
                    size: 14,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),

          // Title & Subtitle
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
                    letterSpacing: -0.1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Scan an item to identify recyclable materials',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 10),

                // Button CTA
                ElevatedButton.icon(
                  onPressed: () => onSelectTab(1),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                  label: Text(
                    'Scan Waste',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).buttonText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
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

  /// 4. QUICK ACTIONS SECTION (Responsive Grid across Mobile / Tablet / Desktop)
  Widget _buildQuickActionsSection(BuildContext context) {
    final actions = <Widget>[
      _buildActionTile(
        context: context,
        title: 'Estimate Scrap Value',
        description: 'Know what your waste is worth',
        icon: Icons.currency_rupee_rounded,
        color: const Color(0xFFE65100),
        onTap: () {
          Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const ValuationScreen()));
        },
      ),
      _buildActionTile(
        context: context,
        title: 'Smart Negotiation',
        description: 'Compare buyer quotes, pooling & auction net returns',
        icon: Icons.trending_up_rounded,
        color: const Color(0xFF00695C),
        onTap: () {
          Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const NegotiationScreen()));
        },
      ),
      _buildActionTile(
        context: context,
        title: 'Find Recyclers',
        description: 'Connect with recycling partners',
        icon: Icons.location_on_rounded,
        color: const Color(0xFF1976D2),
        onTap: () => onSelectTab(2),
      ),
      _buildActionTile(
        context: context,
        title: 'Scrap Auctions',
        description:
            'Individual & collective sealed-bid marketplace for recyclers',
        icon: Icons.gavel_rounded,
        color: const Color(0xFF2E7D32),
        onTap: () {
          Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const AuctionsScreen()));
        },
      ),
      _buildActionTile(
        context: context,
        title: 'Waste Listings',
        description: 'Post scrap bundles or view open listings',
        icon: Icons.inventory_2_outlined,
        color: const Color(0xFF00796B),
        onTap: () {
          Navigator.of(
            context,
          ).push(PageTransitions.slideFadeRoute(const WasteListingsScreen()));
        },
      ),
      _buildActionTile(
        context: context,
        title: 'Pickups & Settlements',
        description: 'Schedule pickups and view verified payouts',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF5E35B1),
        onTap: () {
          Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const PickupsScreen()));
        },
      ),
      _buildActionTile(
        context: context,
        title: 'ScrapDNA Passport',
        description: 'Issue and verify QR traceability codes',
        icon: Icons.qr_code_2_rounded,
        color: const Color(0xFF00838F),
        onTap: () {
          Navigator.of(context)
              .push(PageTransitions.slideFadeRoute(const ScrapDnaScreen()));
        },
      ),
      if (AuthService.instance.currentUser?.role == UserRole.kabadiwala ||
          AuthService.instance.currentUser?.role == UserRole.admin) ...[
        _buildActionTile(
          context: context,
          title: 'Collector Business Hub',
          description:
              'Manage customers, inventory, sales ledger & daily cashbook',
          icon: Icons.account_balance_wallet_outlined,
          color: const Color(0xFF1B5E20),
          onTap: () {
            Navigator.of(context).push(
              PageTransitions.slideFadeRoute(const CollectorBusinessScreen()),
            );
          },
        ),
        _buildActionTile(
          context: context,
          title: 'Collective Scrap Pooling',
          description:
              'Join collector groups, pool compatible scrap & match pools',
          icon: Icons.workspaces_outline,
          color: const Color(0xFF00695C),
          onTap: () {
            Navigator.of(context).push(
              PageTransitions.slideFadeRoute(const CollectorPoolingScreen()),
            );
          },
        ),
        _buildActionTile(
          context: context,
          title: 'Worker Training & Welfare',
          description:
              'Multilingual training, PPE safety, verified welfare & support',
          icon: Icons.health_and_safety_outlined,
          color: const Color(0xFF2E7D32),
          onTap: () {
            Navigator.of(context)
                .push(PageTransitions.slideFadeRoute(const WorkerHubScreen()));
          },
        ),
      ],
      if (AuthService.instance.currentUser?.role == UserRole.recycler)
        _buildActionTile(
          context: context,
          title: 'Safety & Training Resources',
          description:
              'Safe material handling guides, PPE checklists & worker support',
          icon: Icons.health_and_safety_outlined,
          color: const Color(0xFF2E7D32),
          onTap: () {
            Navigator.of(context).push(
              PageTransitions.slideFadeRoute(
                const WorkerHubScreen(initialTab: 1),
              ),
            );
          },
        ),
      if (AuthService.instance.currentUser?.role == UserRole.admin)
        _buildActionTile(
          context: context,
          title: 'Admin Workspace',
          description: 'Manage users, verify recyclers, and set rates',
          icon: Icons.admin_panel_settings_outlined,
          color: const Color(0xFFB71C1C),
          onTap: () {
            Navigator.of(context).push(
              PageTransitions.slideFadeRoute(const AdminDashboardScreen()),
            );
          },
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Quick Actions',
          style: TextStyle(
            fontSize: AppTypography.of(context).sectionHeading,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        ResponsiveGrid(
          mobileColumns: 1,
          tabletColumns: 2,
          desktopColumns: 3,
          spacing: 12,
          runSpacing: 12,
          children: actions,
        ),
      ],
    );
  }

  Widget _buildActionTile({
    required BuildContext context,
    required String title,
    required String description,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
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
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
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
            size: 22,
          ),
        ],
      ),
    );
  }

  /// 5. RECENT ACTIVITY SECTION (Live DB Activity / Empty State)
  Widget _buildRecentActivitySection({required bool isAuthenticated}) {
    final activities = _analytics?.recentActivities ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Recent Activity',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTypography.of(context).sectionHeading,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderLight),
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
          ],
        ),
        const SizedBox(height: 12),
        if (!isAuthenticated)
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Text(
              'No recorded recycling activity yet. Sign in to view persisted listings and verified settlements.',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            ),
          )
        else if (activities.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Text(
              'No recorded recycling activity yet. Post a scrap listing or complete a pickup to track impact.',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            ),
          )
        else
          ...activities.map(
            (activity) => Padding(
              padding: const EdgeInsets.only(bottom: 10.0),
              child: AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        activity.kind == 'transaction'
                            ? Icons.payments_outlined
                            : Icons.inventory_2_outlined,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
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
                          const SizedBox(height: 2),
                          Text(
                            'Status: ${activity.status}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (activity.amountInr != null)
                      Text(
                        'INR ${activity.amountInr!.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
