import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../models/route_trip_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/route_trip_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/notifications/notification_badge_button.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../home/home_screen.dart';
import '../onboarding/role_onboarding_screen.dart';
import 'admin_payments_screen.dart';
import 'admin_worker_programme_tab.dart';

/// Admin-only Governance Workspace for Users, Recyclers, Materials/Rates, Moderation & Analytics.
class AdminDashboardScreen extends StatefulWidget {
  final EcosystemService? ecosystemService;
  final RouteTripService? routeTripService;

  const AdminDashboardScreen({
    super.key,
    this.ecosystemService,
    this.routeTripService,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  EcosystemService get _service =>
      widget.ecosystemService ?? EcosystemService.instance;

  RouteTripService get _routeTripService =>
      widget.routeTripService ?? RouteTripService.instance;

  final _userSearchCtrl = TextEditingController();
  final _listingSearchCtrl = TextEditingController();
  final _auditSearchCtrl = TextEditingController();
  String _auditFilter = '';

  bool _isLoading = false;
  String? _error;

  AnalyticsSummaryModel? _overview;
  List<UserModel> _users = [];
  List<RecyclerProfileModel> _recyclers = [];
  List<AdminMaterialRateModel> _rates = [];
  List<WasteListingModel> _listings = [];
  List<TransactionModel> _transactions = [];
  List<PickupRequestModel> _pickups = [];
  List<AuditLogModel> _auditLogs = [];
  AdminTripsOverviewModel? _tripsOverview;

  @override
  void initState() {
    super.initState();
    final user = AuthService.instance.currentUser;
    if (user != null && user.role == UserRole.admin) {
      _loadDashboardData();
    }
  }

  @override
  void dispose() {
    _userSearchCtrl.dispose();
    _listingSearchCtrl.dispose();
    _auditSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSafeAdminAction(
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    try {
      await action();
      await _loadDashboardData();
      if (mounted && successMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Admin action failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchAnalyticsSummary(),
        _service.fetchAdminUsers(query: _userSearchCtrl.text),
        _service.fetchRecyclers(),
        _service.fetchAdminMaterialRates(),
        _service.fetchAdminListings(query: _listingSearchCtrl.text),
        _service.fetchAdminTransactions(),
        _service.fetchPickups().catchError((_) => <PickupRequestModel>[]),
        _service.fetchAdminAuditLogs().catchError((_) => <AuditLogModel>[]),
        _routeTripService
            .fetchAdminTripsOverview()
            .then<AdminTripsOverviewModel?>((v) => v)
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _overview = results[0] as AnalyticsSummaryModel;
        _users = results[1] as List<UserModel>;
        _recyclers = results[2] as List<RecyclerProfileModel>;
        _rates = results[3] as List<AdminMaterialRateModel>;
        _listings = results[4] as List<WasteListingModel>;
        _transactions = results[5] as List<TransactionModel>;
        _pickups = results[6] as List<PickupRequestModel>;
        _auditLogs = results[7] as List<AuditLogModel>;
        _tripsOverview = results[8] as AdminTripsOverviewModel?;
        _isLoading = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    }
  }

  Future<bool> _confirmAction(String title, String body) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: title,
        maxWidth: 440,
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _openCreateMaterialDialog() async {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: 'plastic');

    final res = await showDialog<({String id, String name, String cat})>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Add Material Category',
        maxWidth: 460,
        disposeOnUnmount: [idCtrl, nameCtrl, catCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: idCtrl,
              decoration: const InputDecoration(
                labelText: 'Material ID (slug, e.g. ldpe_plastic)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Display Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: catCtrl,
              decoration: const InputDecoration(labelText: 'Category Group'),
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
            onPressed: () => Navigator.of(ctx).pop((
              id: idCtrl.text.trim(),
              name: nameCtrl.text.trim(),
              cat: catCtrl.text.trim(),
            )),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (res == null || !mounted) return;
    if (res.id.length < 2 || res.name.length < 2 || res.cat.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter valid material ID, display name, and category.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    await _runSafeAdminAction(
      () => _service.createAdminMaterial(
        id: res.id,
        name: res.name,
        categoryId: res.cat,
      ),
      successMessage: 'Material category added.',
    );
  }

  Future<void> _openPublishRateDialog(AdminMaterialRateModel mat) async {
    final rateCtrl = TextEditingController(
      text: mat.ratePerKg?.toStringAsFixed(2) ?? '',
    );
    final srcCtrl = TextEditingController(
      text: mat.pricingSource ?? 'Admin Verified Market Rate',
    );
    final cityCtrl = TextEditingController();

    final res = await showDialog<({String rate, String src, String city})>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Update Rate • ${mat.name}',
        maxWidth: 460,
        disposeOnUnmount: [rateCtrl, srcCtrl, cityCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: rateCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Rate (INR/kg)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: srcCtrl,
              decoration: const InputDecoration(labelText: 'Pricing Source'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: cityCtrl,
              decoration: const InputDecoration(
                labelText: 'City Override (leave blank for default)',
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
            onPressed: () => Navigator.of(ctx).pop((
              rate: rateCtrl.text.trim(),
              src: srcCtrl.text.trim(),
              city: cityCtrl.text.trim(),
            )),
            child: const Text('Publish Rate'),
          ),
        ],
      ),
    );
    if (res == null || !mounted) return;
    final parsedRate = double.tryParse(res.rate);
    if (parsedRate == null || parsedRate <= 0 || res.src.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a positive INR/kg rate and valid pricing source.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    await _runSafeAdminAction(
      () => _service.upsertAdminMarketRate(
        materialId: mat.id,
        ratePerKg: parsedRate,
        pricingSource: res.src,
        city: res.city.isEmpty ? null : res.city,
      ),
      successMessage: 'Market rate published for ${mat.name}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = AuthService.instance.currentUser;
    if (currentUser == null || currentUser.role != UserRole.admin) {
      return Theme(
        data: AppTheme.themeForContext(context),
        child: Scaffold(
          appBar: AppBar(title: const Text('Admin Workspace')),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Access Denied: Admin role is required to open the Governance Workspace.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      );
    }

    final isCompactMobile = MediaQuery.sizeOf(context).width < 600;
    final hasInitialData =
        _overview != null || _users.isNotEmpty || _recyclers.isNotEmpty;

    return Theme(
      data: AppTheme.themeForContext(context),
      child: DefaultTabController(
      length: 8,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          centerTitle: false,
          title: Text(
            isCompactMobile ? 'Admin Console' : 'Admin Governance Workspace',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (!isCompactMobile) ...[
              IconButton(
                icon: const Icon(Icons.report_problem_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    PageTransitions.slideFadeRoute(const DisputeCentreScreen()),
                  );
                },
                tooltip: 'Dispute Resolution Queue',
              ),
              IconButton(
                icon: const Icon(Icons.checklist_rtl_rounded),
                onPressed: () {
                  Navigator.of(context).push(
                    PageTransitions.slideFadeRoute(const RoleOnboardingScreen()),
                  );
                },
                tooltip: 'Governance Walkthrough',
              ),
              IconButton(
                icon: const Icon(Icons.payments_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    PageTransitions.slideFadeRoute(const AdminPaymentsScreen()),
                  );
                },
                tooltip: 'Payments & Receipts Monitor',
              ),
            ],
            const NotificationBadgeButton(
              outlined: false,
              tooltip: 'Admin Notifications',
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _isLoading ? null : _loadDashboardData,
              tooltip: 'Reload Admin Data',
            ),
            if (isCompactMobile)
              PopupMenuButton<String>(
                tooltip: 'More Admin Actions',
                onSelected: (value) async {
                  if (value == 'disputes') {
                    Navigator.of(context).push(
                      PageTransitions.slideFadeRoute(
                        const DisputeCentreScreen(),
                      ),
                    );
                  } else if (value == 'payments') {
                    Navigator.of(context).push(
                      PageTransitions.slideFadeRoute(
                        const AdminPaymentsScreen(),
                      ),
                    );
                  } else if (value == 'walkthrough') {
                    Navigator.of(context).push(
                      PageTransitions.slideFadeRoute(
                        const RoleOnboardingScreen(),
                      ),
                    );
                  } else if (value == 'home') {
                    Navigator.of(context).pushReplacement(
                      PageTransitions.fadeRoute(const HomeScreen()),
                    );
                  } else if (value == 'logout') {
                    final ok = await _confirmAction(
                      'Sign Out',
                      'End this administrator governance session on this device?',
                    );
                    if (!ok) return;
                    await AuthService.instance.signOut();
                    if (!context.mounted) return;
                    Navigator.of(context).pushAndRemoveUntil(
                      PageTransitions.fadeRoute(const LoginScreen()),
                      (_) => false,
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'payments',
                    child: Text('Payments & Receipts'),
                  ),
                  PopupMenuItem(
                    value: 'disputes',
                    child: Text('Dispute Queue'),
                  ),
                  PopupMenuItem(
                    value: 'walkthrough',
                    child: Text('Governance Walkthrough'),
                  ),
                  PopupMenuItem(
                    value: 'home',
                    child: Text('Ecosystem Dashboard'),
                  ),
                  PopupMenuItem(
                    value: 'logout',
                    child: Text('Sign Out'),
                  ),
                ],
              )
            else ...[
              IconButton(
                icon: const Icon(Icons.dashboard_outlined),
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    PageTransitions.fadeRoute(const HomeScreen()),
                  );
                },
                tooltip: 'Open Ecosystem Dashboard',
              ),
              IconButton(
                icon: const Icon(Icons.logout_rounded),
                onPressed: () async {
                  final ok = await _confirmAction(
                    'Sign Out',
                    'End this administrator governance session on this device?',
                  );
                  if (!ok) return;
                  await AuthService.instance.signOut();
                  if (!context.mounted) return;
                  Navigator.of(context).pushAndRemoveUntil(
                    PageTransitions.fadeRoute(const LoginScreen()),
                    (_) => false,
                  );
                },
                tooltip: 'Sign Out',
              ),
            ],
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Users'),
              Tab(text: 'Recyclers'),
              Tab(text: 'Rates'),
              Tab(text: 'Moderation'),
              Tab(text: 'Pickups'),
              Tab(text: 'Audit Logs'),
              Tab(text: 'Worker Programme'),
            ],
          ),
        ),
        body: SafeArea(
          child: _isLoading && !hasInitialData
              ? const Padding(
                  padding: EdgeInsets.all(AppConstants.spacingLg),
                  child: ResponsivePageContainer(
                    child: SkeletonCardList(itemCount: 4, cardHeight: 100),
                  ),
                )
              : _error != null && !hasInitialData
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              style: AdaptiveButtonStyles.inlinePrimary,
                              onPressed: _loadDashboardData,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      if (_isLoading)
                        const LinearProgressIndicator(minHeight: 3),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _buildOverviewTab(),
                            _buildUsersTab(currentUser),
                            _buildRecyclersTab(),
                            _buildRatesTab(),
                            _buildModerationTab(),
                            _buildPickupsTab(),
                            _buildAuditLogsTab(),
                            const AdminWorkerProgrammeTab(),
                          ],
                        ),
                      ),
                    ],
                  ),
        ),
      ),
      ),
    );
  }

  Widget _kpiTile(String label, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.secondaryLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryDark, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab() {
    final s = _overview;
    if (s == null) return const SizedBox.shrink();
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
        ResponsivePageContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ecosystem SQL Summary (${s.scope})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              ResponsiveGrid(
                mobileColumns: 1,
                tabletColumns: 2,
                desktopColumns: 4,
                children: [
                  _kpiTile(
                    'Total Listings',
                    '${s.totalListings} (Open: ${s.openListings})',
                    Icons.inventory_2_outlined,
                  ),
                  _kpiTile(
                    'Completed Pickups',
                    '${s.completedPickups}',
                    Icons.local_shipping_outlined,
                  ),
                  _kpiTile(
                    'Verified Recycled Weight',
                    '${s.totalVerifiedWeightKg.toStringAsFixed(1)} kg',
                    Icons.scale_outlined,
                  ),
                  _kpiTile(
                    'Estimated CO2e Saved',
                    '${s.estimatedCo2SavedKg.toStringAsFixed(1)} kg',
                    Icons.eco_outlined,
                  ),
                  _kpiTile(
                    'Verified Transactions',
                    'INR ${s.totalTransactionAmountInr.toStringAsFixed(2)}',
                    Icons.currency_rupee_rounded,
                  ),
                  _kpiTile(
                    'Verified Recyclers',
                    '${s.verifiedRecyclersCount}',
                    Icons.factory_outlined,
                  ),
                  _kpiTile(
                    'ScrapDNA Passports',
                    '${s.totalScrapDnaPassports}',
                    Icons.qr_code_2_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Recent Platform Transactions (${_transactions.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              if (_transactions.isEmpty)
                const Text('No settled transactions recorded yet.')
              else if (isDesktop)
                DesktopDataTableCard(
                  columns: const [
                    DataColumn(label: Text('Material')),
                    DataColumn(label: Text('Verified Weight')),
                    DataColumn(label: Text('Reference')),
                    DataColumn(label: Text('Amount')),
                  ],
                  rows: _transactions
                      .map(
                        (tx) => DataRow(
                          cells: [
                            DataCell(Text(tx.materialCategory)),
                            DataCell(
                              Text('${tx.verifiedWeightKg.toStringAsFixed(1)} kg'),
                            ),
                            DataCell(Text(tx.referenceCode ?? tx.id)),
                            DataCell(
                              Text('INR ${tx.totalAmountInr.toStringAsFixed(2)}'),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                )
              else
                ..._transactions.map(
                  (tx) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        title: Text(
                          '${tx.materialCategory} • ${tx.verifiedWeightKg.toStringAsFixed(1)} kg',
                        ),
                        subtitle: Text('Ref: ${tx.referenceCode ?? tx.id}'),
                        trailing: Text(
                          'INR ${tx.totalAmountInr.toStringAsFixed(2)}',
                        ),
                      ),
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

  Widget _buildUsersTab(UserModel adminUser) {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
        ResponsivePageContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _userSearchCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Search users by name/email/phone...',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                      onSubmitted: (_) => _loadDashboardData(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: _loadDashboardData,
                    child: const Text('Search'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (isDesktop)
                DesktopDataTableCard(
                  columns: const [
                    DataColumn(label: Text('User')),
                    DataColumn(label: Text('Contact')),
                    DataColumn(label: Text('Role')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: _users
                      .map(
                        (u) => DataRow(
                          cells: [
                            DataCell(Text(u.name)),
                            DataCell(Text(u.emailOrPhone)),
                            DataCell(
                              DropdownButton<UserRole>(
                                value: u.role,
                                items: UserRole.values
                                    .where(
                                      (r) =>
                                          r != UserRole.admin || r == u.role,
                                    )
                                    .map(
                                      (r) => DropdownMenuItem(
                                        value: r,
                                        child: Text(r.apiValue),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (nextRole) async {
                                  if (nextRole == null || nextRole == u.role) {
                                    return;
                                  }
                                  final confirmed = await _confirmAction(
                                    'Change User Role',
                                    'Change ${u.name} role from ${u.role.apiValue} to ${nextRole.apiValue}?',
                                  );
                                  if (!confirmed) return;
                                  await _runSafeAdminAction(
                                    () => _service.updateAdminUserRole(
                                      userId: u.id,
                                      role: nextRole,
                                      reason: 'Admin governance review',
                                    ),
                                    successMessage:
                                        'Updated role for ${u.name}.',
                                  );
                                },
                              ),
                            ),
                            DataCell(
                              u.id != adminUser.id
                                  ? TextButton(
                                      onPressed: () async {
                                        final confirmed = await _confirmAction(
                                          u.isActive
                                              ? 'Deactivate Account'
                                              : 'Activate Account',
                                          '${u.isActive ? 'Deactivate' : 'Reactivate'} ${u.name}?',
                                        );
                                        if (!confirmed) return;
                                        await _runSafeAdminAction(
                                          () => _service.updateAdminUserStatus(
                                            userId: u.id,
                                            isActive: !u.isActive,
                                          ),
                                          successMessage:
                                              'Updated status for ${u.name}.',
                                        );
                                      },
                                      child: Text(
                                        u.isActive ? 'Deactivate' : 'Activate',
                                      ),
                                    )
                                  : const Text('Current Admin'),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                )
              else
                ..._users.map(
                  (u) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${u.name} (${u.emailOrPhone})',
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                ),
                                Chip(label: Text(u.role.apiValue)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                DropdownButton<UserRole>(
                                  value: u.role,
                                  items: UserRole.values
                                      .where(
                                        (r) => r != UserRole.admin || r == u.role,
                                      )
                                      .map(
                                        (r) => DropdownMenuItem(
                                          value: r,
                                          child: Text(r.apiValue),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (nextRole) async {
                                    if (nextRole == null || nextRole == u.role) {
                                      return;
                                    }
                                    final messenger = ScaffoldMessenger.of(context);
                                    final confirmed = await _confirmAction(
                                      'Change User Role',
                                      'Change ${u.name} role from ${u.role.apiValue} to ${nextRole.apiValue}?',
                                    );
                                    if (!confirmed) return;
                                    try {
                                      await _service.updateAdminUserRole(
                                        userId: u.id,
                                        role: nextRole,
                                        reason: 'Admin governance review',
                                      );
                                      await _loadDashboardData();
                                    } on EcosystemException catch (e) {
                                      if (!mounted) return;
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(e.message),
                                          backgroundColor: AppColors.error,
                                        ),
                                      );
                                    }
                                  },
                                ),
                                if (u.id != adminUser.id)
                                  TextButton(
                                    onPressed: () async {
                                      final confirmed = await _confirmAction(
                                        u.isActive
                                            ? 'Deactivate Account'
                                            : 'Activate Account',
                                        '${u.isActive ? 'Deactivate' : 'Reactivate'} ${u.name}?',
                                      );
                                      if (!confirmed) return;
                                      await _runSafeAdminAction(
                                        () => _service.updateAdminUserStatus(
                                          userId: u.id,
                                          isActive: !u.isActive,
                                        ),
                                        successMessage:
                                            'Updated status for ${u.name}.',
                                      );
                                    },
                                    child: Text(
                                      u.isActive ? 'Deactivate' : 'Activate',
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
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

  Widget _buildRecyclersTab() {
    if (_recyclers.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadDashboardData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text('No recycler facilities registered yet.'),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
        ResponsivePageContainer(
          child: ResponsiveGrid(
            mobileColumns: 1,
            tabletColumns: 2,
            desktopColumns: 3,
            children: _recyclers
                .map(
                  (r) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  r.facilityName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: AppTypography.of(context)
                                        .cardHeading,
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text(r.verificationStatus.toUpperCase()),
                                backgroundColor: r.isVerified
                                    ? AppColors.successContainer
                                    : r.verificationStatus == 'rejected'
                                        ? AppColors.errorContainer
                                        : AppColors.warningContainer,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${r.city ?? 'Unknown city'}${r.licenseNumber != null ? ' • Lic: ${r.licenseNumber}' : ''}${r.hasEvidence ? ' • Evidence attached' : ' • No evidence uploaded'}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (r.adminRemarks != null &&
                              r.adminRemarks!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Remarks: ${r.adminRemarks}',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (!r.isVerified)
                                ElevatedButton(
                                  style: AdaptiveButtonStyles.inlinePrimary,
                                  onPressed: () async {
                                    final confirmed = await _confirmAction(
                                      'Verify Recycler Facility',
                                      'Approve ${r.facilityName} for verified recycler auction participation?',
                                    );
                                    if (!confirmed) return;
                                    await _runSafeAdminAction(
                                      () => _service.verifyRecycler(
                                        recyclerId: r.id,
                                        isVerified: true,
                                        verificationStatus: 'verified',
                                        adminRemarks:
                                            'Verified by platform admin.',
                                      ),
                                      successMessage:
                                          '${r.facilityName} verified.',
                                    );
                                  },
                                  child: const Text('Verify'),
                                ),
                              OutlinedButton(
                                style: AdaptiveButtonStyles.inlineOutlined,
                                onPressed: () async {
                                  final remarkCtrl = TextEditingController();
                                  final remark = await showDialog<String>(
                                    context: context,
                                    builder: (ctx) => ResponsiveDialog(
                                      title: 'Reject ${r.facilityName}',
                                      maxWidth: 440,
                                      disposeOnUnmount: [remarkCtrl],
                                      content: TextField(
                                        controller: remarkCtrl,
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Rejection Reason / Remarks (required)',
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(),
                                          child: const Text('Cancel'),
                                        ),
                                        ElevatedButton(
                                          style:
                                              AdaptiveButtonStyles.inlinePrimary,
                                          onPressed: () => Navigator.of(ctx)
                                              .pop(remarkCtrl.text.trim()),
                                          child: const Text('Submit Rejection'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (remark == null) return;
                                  if (remark.isEmpty) {
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Provide a rejection reason.',
                                        ),
                                        backgroundColor: AppColors.error,
                                      ),
                                    );
                                    return;
                                  }
                                  await _runSafeAdminAction(
                                    () => _service.verifyRecycler(
                                      recyclerId: r.id,
                                      isVerified: false,
                                      verificationStatus: 'rejected',
                                      adminRemarks: remark,
                                    ),
                                    successMessage:
                                        'Updated review status for ${r.facilityName}.',
                                  );
                                },
                                child: Text(
                                  r.isVerified ? 'Revoke / Reject' : 'Reject',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildRatesTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: _openCreateMaterialDialog,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add Material Category'),
                  ),
                ),
                const SizedBox(height: 12),
                if (isDesktop && _rates.isNotEmpty)
                  DesktopDataTableCard(
                    columns: const [
                      DataColumn(label: Text('Material')),
                      DataColumn(label: Text('Verified Rate')),
                      DataColumn(label: Text('Source')),
                      DataColumn(label: Text('Action')),
                    ],
                    rows: _rates
                        .map(
                          (mat) => DataRow(
                            cells: [
                              DataCell(Text(mat.name)),
                              DataCell(
                                Text(
                                  mat.ratePerKg != null
                                      ? 'INR ${mat.ratePerKg!.toStringAsFixed(2)}/kg'
                                      : 'Not configured',
                                ),
                              ),
                              DataCell(Text(mat.pricingSource ?? '-')),
                              DataCell(
                                TextButton(
                                  onPressed: () => _openPublishRateDialog(mat),
                                  child: const Text('Set Rate'),
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  )
                else
                  ResponsiveGrid(
                    mobileColumns: 1,
                    tabletColumns: 2,
                    desktopColumns: 3,
                    children: _rates
                        .map(
                          (mat) => Card(
                            child: ListTile(
                              title: Text(mat.name),
                              subtitle: Text(
                                mat.ratePerKg != null
                                    ? 'INR ${mat.ratePerKg!.toStringAsFixed(2)}/kg (${mat.pricingSource ?? 'Verified'})'
                                    : 'No verified rate configured yet',
                              ),
                              trailing: TextButton(
                                onPressed: () => _openPublishRateDialog(mat),
                                child: const Text('Set Rate'),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModerationTab() {
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
        ResponsivePageContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _listingSearchCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Search listings by title/category/city...',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                      onSubmitted: (_) => _loadDashboardData(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: _loadDashboardData,
                    child: const Text('Filter'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_listings.isEmpty)
                const Text('No listings match current filter.')
              else
                ResponsiveGrid(
                  mobileColumns: 1,
                  tabletColumns: 2,
                  desktopColumns: 3,
                  children: _listings
                      .map(
                        (lst) => Card(
                          child: ListTile(
                            title: Text('${lst.title} (${lst.category})'),
                            subtitle: Text(
                              '${lst.estimatedWeightKg.toStringAsFixed(1)} kg • Status: ${lst.status.displayLabel}',
                            ),
                            trailing: lst.status != ListingStatus.cancelled
                                ? TextButton(
                                    onPressed: () async {
                                      final ok = await _confirmAction(
                                        'Cancel Listing',
                                        'Moderate and cancel "${lst.title}"?',
                                      );
                                      if (!ok) return;
                                      await _runSafeAdminAction(
                                        () => _service.moderateAdminListing(
                                          listingId: lst.id,
                                          status: 'cancelled',
                                          reason: 'Admin moderation',
                                        ),
                                        successMessage:
                                            'Listing "${lst.title}" cancelled.',
                                      );
                                    },
                                    child: const Text(
                                      'Cancel',
                                      style: TextStyle(color: AppColors.error),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      )
                      .toList(),
                ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildPickupsTab() {
    final trips = _tripsOverview;
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          if (trips != null)
            ResponsivePageContainer(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: AppCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active Collector Trips (Operational Overview)',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Active trips: ${trips.activeTripCount} • Paused trips: ${trips.pausedTripCount}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (trips.trips.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ...trips.trips.map(
                          (t) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '• ${t.collectorName} — ${t.routeTitle ?? 'Daily Route'} '
                              '(${t.completedStops}/${t.totalStops} stops • ${t.status.toUpperCase()})',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          if (_pickups.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('No platform pickups recorded yet.')),
            )
          else
            ResponsivePageContainer(
              child: ResponsiveGrid(
                mobileColumns: 1,
                tabletColumns: 2,
                desktopColumns: 3,
                children: _pickups
                    .map(
                      (p) => Card(
                        child: ListTile(
                          title: Text(
                            '${p.listingTitle ?? p.listingCategory ?? p.listingId} • ${p.status}',
                          ),
                          subtitle: Text(
                            'Weight: ${p.actualWeightKg?.toStringAsFixed(1) ?? 'Pending'} kg • '
                            'Payout: ${p.totalPayoutInr != null ? 'INR ${p.totalPayoutInr!.toStringAsFixed(2)}' : 'Pending'}',
                          ),
                          trailing: Text('${p.statusHistory.length} steps'),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAuditLogsTab() {
    if (_auditLogs.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadDashboardData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text('No security audit events recorded yet.'),
              ),
            ),
          ],
        ),
      );
    }
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    final filteredLogs = _auditLogs.where((log) {
      if (_auditFilter.isEmpty) return true;
      final q = _auditFilter.toLowerCase();
      return log.action.toLowerCase().contains(q) ||
          log.resourceType.toLowerCase().contains(q) ||
          (log.resourceId ?? '').toLowerCase().contains(q) ||
          (log.detail ?? '').toLowerCase().contains(q);
    }).toList();

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _auditSearchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Filter audit events by action, resource, or detail...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _auditFilter.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _auditSearchCtrl.clear();
                              setState(() => _auditFilter = '');
                            },
                          )
                        : null,
                  ),
                  onChanged: (v) => setState(() => _auditFilter = v.trim()),
                ),
                const SizedBox(height: 12),
                if (filteredLogs.isEmpty)
                  const AppCard(
                    child: Text('No audit events match your filter.'),
                  )
                else if (isDesktop)
                  DesktopDataTableCard(
                    columns: const [
                      DataColumn(label: Text('Action')),
                      DataColumn(label: Text('Resource')),
                      DataColumn(label: Text('Detail')),
                    ],
                    rows: filteredLogs
                        .map(
                          (log) => DataRow(
                            cells: [
                              DataCell(Text(log.action)),
                              DataCell(
                                Text(
                                  '${log.resourceType}${log.resourceId != null ? ' (${log.resourceId})' : ''}',
                                ),
                              ),
                              DataCell(
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  child: Text(log.detail ?? '-'),
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  )
                else
                  ...filteredLogs.map(
                    (log) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.security_rounded,
                            color: AppColors.primary,
                          ),
                          title: Text(log.action),
                          subtitle: Text(
                            '${log.resourceType}${log.resourceId != null ? ' (${log.resourceId})' : ''}'
                            '${log.detail != null && log.detail!.isNotEmpty ? ' • ${log.detail}' : ''}',
                          ),
                        ),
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
}
