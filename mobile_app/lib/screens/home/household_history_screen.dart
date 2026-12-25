import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/listing_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../listings/waste_listings_screen.dart';
import '../pickups/pickups_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';

enum _HistoryTypeFilter { all, pickups, listings, transactions, scrapDna }

enum _HistoryStatusFilter { all, completed, pending, cancelledOrRejected }

enum _TimelineKind { pickup, listing, transaction, scrapDna }

class _TimelineEntry {
  final String id;
  final _TimelineKind kind;
  final String title;
  final String subtitle;
  final String statusLabel;
  final _HistoryStatusFilter statusBucket;
  final String material;
  final double? weightKg;
  final bool weightIsVerified;
  final double? amountInr;
  final String? amountStatusLabel;
  final Color? amountColor;
  final DateTime timestamp;
  final String? linkedPassportCode;
  final String? sourceListingId;
  final String? sourcePickupId;
  final VoidCallback onTap;

  const _TimelineEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.statusBucket,
    required this.material,
    this.weightKg,
    this.weightIsVerified = false,
    this.amountInr,
    this.amountStatusLabel,
    this.amountColor,
    required this.timestamp,
    this.linkedPassportCode,
    this.sourceListingId,
    this.sourcePickupId,
    required this.onTap,
  });
}

class _MaterialBreakdownRow {
  final String material;
  final double verifiedWeightKg;
  final double confirmedAmountInr;
  final double unconfirmedRecordedAmountInr;
  final double otherStatusAmountInr;
  final int transactionCount;

  const _MaterialBreakdownRow({
    required this.material,
    required this.verifiedWeightKg,
    required this.confirmedAmountInr,
    required this.unconfirmedRecordedAmountInr,
    required this.otherStatusAmountInr,
    required this.transactionCount,
  });
}

/// Household Recycling History, Chronological Activity Timeline & Verified Impact (Chunk 3).
class HouseholdHistoryScreen extends StatefulWidget {
  final EcosystemService? ecosystemService;
  final ListingService? listingService;

  const HouseholdHistoryScreen({
    super.key,
    this.ecosystemService,
    this.listingService,
  });

  @override
  State<HouseholdHistoryScreen> createState() => _HouseholdHistoryScreenState();
}

class _HouseholdHistoryScreenState extends State<HouseholdHistoryScreen> {
  EcosystemService get _ecosystem =>
      widget.ecosystemService ?? EcosystemService.instance;
  ListingService get _listingService =>
      widget.listingService ?? ListingService.instance;

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  _HistoryTypeFilter _typeFilter = _HistoryTypeFilter.all;
  _HistoryStatusFilter _statusFilter = _HistoryStatusFilter.all;

  bool _isLoading = false;
  String? _error;
  List<WasteListingModel> _listings = const [];
  List<PickupRequestModel> _pickups = const [];
  List<TransactionModel> _transactions = const [];
  List<ScrapDnaPassportModel> _passports = const [];
  AnalyticsSummaryModel? _analytics;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      if (!mounted) return;
      setState(() => _searchQuery = _searchCtrl.text.trim().toLowerCase());
    });
    if (AuthService.instance.isAuthenticated) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    if (!AuthService.instance.isAuthenticated) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final listingsFuture = _listingService.fetchListings(mineOnly: true);
      final pickupsFuture = _ecosystem.fetchPickups();
      final txFuture = _ecosystem.fetchTransactions();
      final passportsFuture = _ecosystem.fetchMyScrapDnaPassports().catchError(
        (_) => <ScrapDnaPassportModel>[],
      );
      final analyticsFuture = _ecosystem
          .fetchAnalyticsSummary()
          .then<AnalyticsSummaryModel?>((v) => v)
          .catchError((_) => null);

      final core = await Future.wait([
        listingsFuture,
        pickupsFuture,
        txFuture,
        passportsFuture,
        analyticsFuture,
      ]);

      if (!mounted) return;
      setState(() {
        _listings = core[0] as List<WasteListingModel>;
        _pickups = core[1] as List<PickupRequestModel>;
        _transactions = core[2] as List<TransactionModel>;
        _passports = core[3] as List<ScrapDnaPassportModel>;
        _analytics = core[4] as AnalyticsSummaryModel?;
        _isLoading = false;
      });
    } on ListingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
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

  static String _normalizedPaymentStatus(TransactionModel tx) =>
      tx.paymentStatus.trim().toLowerCase();

  double get _totalVerifiedWeightKg =>
      _transactions.fold<double>(0.0, (sum, tx) => sum + tx.verifiedWeightKg);

  double get _confirmedEarningsInr => _transactions
      .where((tx) => _normalizedPaymentStatus(tx) == 'confirmed')
      .fold<double>(0.0, (sum, tx) => sum + tx.totalAmountInr);

  double get _unconfirmedRecordedInr => _transactions
      .where((tx) => _normalizedPaymentStatus(tx) == 'recorded')
      .fold<double>(0.0, (sum, tx) => sum + tx.totalAmountInr);

  double get _otherStatusAmountInr => _transactions
      .where((tx) {
        final st = _normalizedPaymentStatus(tx);
        return st != 'confirmed' && st != 'recorded';
      })
      .fold<double>(0.0, (sum, tx) => sum + tx.totalAmountInr);

  int get _confirmedTxCount => _transactions
      .where((tx) => _normalizedPaymentStatus(tx) == 'confirmed')
      .length;

  int get _unconfirmedRecordedTxCount => _transactions
      .where((tx) => _normalizedPaymentStatus(tx) == 'recorded')
      .length;

  int get _otherStatusTxCount =>
      _transactions.length - _confirmedTxCount - _unconfirmedRecordedTxCount;

  String _buildEarningsSubtitle() {
    final parts = <String>[];
    if (_unconfirmedRecordedInr > 0) {
      parts.add(
        'Unconfirmed recorded: INR ${_unconfirmedRecordedInr.toStringAsFixed(2)} ($_unconfirmedRecordedTxCount pending)',
      );
    }
    if (_otherStatusAmountInr > 0 || _otherStatusTxCount > 0) {
      parts.add(
        'Other status: INR ${_otherStatusAmountInr.toStringAsFixed(2)} ($_otherStatusTxCount tx)',
      );
    }
    if (parts.isNotEmpty) return parts.join(' • ');
    if (_confirmedTxCount > 0) {
      return '$_confirmedTxCount confirmed settlement(s)';
    }
    return 'No confirmed payouts yet';
  }

  String _buildMaterialBreakdownAmountLine(_MaterialBreakdownRow row) {
    final parts = <String>[
      'Confirmed: INR ${row.confirmedAmountInr.toStringAsFixed(2)}',
    ];
    if (row.unconfirmedRecordedAmountInr > 0) {
      parts.add(
        'Unconfirmed recorded: INR ${row.unconfirmedRecordedAmountInr.toStringAsFixed(2)}',
      );
    }
    if (row.otherStatusAmountInr > 0) {
      parts.add(
        'Other status: INR ${row.otherStatusAmountInr.toStringAsFixed(2)}',
      );
    }
    return parts.join(' • ');
  }

  AnalyticsSummaryModel? get _substantiatedCo2Summary {
    final s = _analytics;
    if (s == null || !s.hasReportedCo2Saved) return null;
    if (s.scope != 'user:household') return null;
    if (_totalVerifiedWeightKg <= 0 || s.totalVerifiedWeightKg <= 0) {
      return null;
    }
    if (s.co2MethodologyNote.trim().isEmpty) return null;
    final factor = s.co2FactorKgPerKg;
    final co2Saved = s.estimatedCo2SavedKg;
    if (factor == null || factor <= 0 || co2Saved <= 0) {
      return null;
    }
    if ((s.totalVerifiedWeightKg - _totalVerifiedWeightKg).abs() > 0.1) {
      return null;
    }
    final expectedCo2 = s.totalVerifiedWeightKg * factor;
    if ((co2Saved - expectedCo2).abs() > 0.05) {
      return null;
    }
    return s;
  }

  int get _completedPickupsCount =>
      _pickups.where((p) => p.status.toLowerCase() == 'completed').length;

  int get _awaitingHandoverCount =>
      _pickups.where((p) => p.status.toLowerCase() == 'collected').length;

  int get _pendingPickupsCount => _pickups.where((p) {
    final s = p.status.toLowerCase();
    return s == 'requested' ||
        s == 'assigned' ||
        s == 'accepted' ||
        s == 'scheduled' ||
        s == 'in_progress';
  }).length;

  int get _cancelledOrRejectedPickupsCount => _pickups.where((p) {
    final s = p.status.toLowerCase();
    return s == 'cancelled' || s == 'rejected';
  }).length;

  double get _estimatedOpenWeightKg => _listings
      .where(
        (l) =>
            l.status == ListingStatus.open ||
            l.status == ListingStatus.draft ||
            l.status == ListingStatus.assigned,
      )
      .fold<double>(0.0, (sum, l) => sum + l.estimatedWeightKg);

  List<_MaterialBreakdownRow> get _materialBreakdown {
    final Map<String, List<TransactionModel>> grouped = {};
    for (final tx in _transactions) {
      final key = tx.materialCategory.trim().isEmpty
          ? 'Uncategorized'
          : tx.materialCategory.trim();
      grouped.putIfAbsent(key, () => []).add(tx);
    }
    final rows =
        grouped.entries.map((e) {
            final kg = e.value.fold<double>(
              0.0,
              (s, tx) => s + tx.verifiedWeightKg,
            );
            final confirmedInr = e.value
                .where((tx) => _normalizedPaymentStatus(tx) == 'confirmed')
                .fold<double>(0.0, (s, tx) => s + tx.totalAmountInr);
            final unconfirmedInr = e.value
                .where((tx) => _normalizedPaymentStatus(tx) == 'recorded')
                .fold<double>(0.0, (s, tx) => s + tx.totalAmountInr);
            final otherInr = e.value
                .where((tx) {
                  final st = _normalizedPaymentStatus(tx);
                  return st != 'confirmed' && st != 'recorded';
                })
                .fold<double>(0.0, (s, tx) => s + tx.totalAmountInr);
            return _MaterialBreakdownRow(
              material: e.key,
              verifiedWeightKg: kg,
              confirmedAmountInr: confirmedInr,
              unconfirmedRecordedAmountInr: unconfirmedInr,
              otherStatusAmountInr: otherInr,
              transactionCount: e.value.length,
            );
          }).toList()
          ..sort((a, b) => b.verifiedWeightKg.compareTo(a.verifiedWeightKg));
    return rows;
  }

  String? _findPassportForListing(String listingId) {
    for (final pp in _passports) {
      if (pp.listingId == listingId) return pp.passportCode;
    }
    return null;
  }

  String? _findPassportForPickup(String pickupId) {
    for (final pp in _passports) {
      if (pp.pickupId == pickupId) return pp.passportCode;
    }
    return null;
  }

  List<_TimelineEntry> get _allTimelineEntries {
    final entries = <_TimelineEntry>[];
    final fallbackEpoch = DateTime.fromMillisecondsSinceEpoch(0);

    for (final tx in _transactions) {
      final normStatus = _normalizedPaymentStatus(tx);
      final bool isConfirmed = normStatus == 'confirmed';
      final bool isRecorded = normStatus == 'recorded';
      final bool isCancelledOrFailed =
          normStatus == 'failed' ||
          normStatus == 'cancelled' ||
          normStatus == 'disputed' ||
          normStatus == 'rejected';
      final String rawUpper = normStatus.isEmpty
          ? 'UNKNOWN'
          : normStatus.toUpperCase();

      final String txStatusLabel = isConfirmed
          ? 'CONFIRMED PAYOUT'
          : (isRecorded ? 'RECORDED (UNCONFIRMED)' : 'PAYMENT: $rawUpper');
      final _HistoryStatusFilter txBucket = isConfirmed
          ? _HistoryStatusFilter.completed
          : (isCancelledOrFailed
                ? _HistoryStatusFilter.cancelledOrRejected
                : _HistoryStatusFilter.pending);
      final String amountPillStatus = isConfirmed
          ? 'Confirmed'
          : (isRecorded ? 'Recorded — Unconfirmed' : 'Status: $rawUpper');
      final Color amountPillColor = isConfirmed
          ? AppColors.primary
          : (isRecorded
                ? AppColors.warning
                : (isCancelledOrFailed
                      ? AppColors.error
                      : AppColors.textSecondary));

      entries.add(
        _TimelineEntry(
          id: 'tx_${tx.id}',
          kind: _TimelineKind.transaction,
          title: 'Settlement • ${tx.materialCategory}',
          subtitle:
              'Ref: ${tx.referenceCode ?? tx.id} • ${tx.verifiedWeightKg.toStringAsFixed(2)} kg @ INR ${tx.ratePerKg.toStringAsFixed(2)}/kg',
          statusLabel: txStatusLabel,
          statusBucket: txBucket,
          material: tx.materialCategory,
          weightKg: tx.verifiedWeightKg,
          weightIsVerified: true,
          amountInr: tx.totalAmountInr,
          amountStatusLabel: amountPillStatus,
          amountColor: amountPillColor,
          timestamp: tx.createdAt ?? fallbackEpoch,
          linkedPassportCode: _findPassportForPickup(tx.pickupId),
          sourcePickupId: tx.pickupId,
          onTap: () => _openScreen(const PickupsScreen()),
        ),
      );
    }

    for (final p in _pickups) {
      final lower = p.status.toLowerCase();
      final isDone = lower == 'completed';
      final isCollected = lower == 'collected';
      final isCancelled = lower == 'cancelled' || lower == 'rejected';
      final bucket = isDone
          ? _HistoryStatusFilter.completed
          : isCancelled
          ? _HistoryStatusFilter.cancelledOrRejected
          : _HistoryStatusFilter.pending;

      String statusText = lower.toUpperCase();
      if (isCollected && !p.householdHandoverConfirmed) {
        statusText = 'COLLECTED • CONFIRM HANDOVER';
      } else if (lower == 'rejected') {
        statusText = 'REJECTED';
      }

      final ts =
          p.completedAt ??
          p.collectedAt ??
          p.updatedAt ??
          p.createdAt ??
          (p.statusHistory.isNotEmpty
              ? p.statusHistory.last.createdAt
              : null) ??
          fallbackEpoch;

      final historyLine = p.statusHistory.isNotEmpty
          ? 'Stages: ${p.statusHistory.map((h) => h.toStatus).join(' -> ')}'
          : (p.scheduledFor ?? p.scheduledWindow ?? 'Pickup request');

      entries.add(
        _TimelineEntry(
          id: 'pk_${p.id}',
          kind: _TimelineKind.pickup,
          title: p.listingTitle ?? 'Pickup Request',
          subtitle: historyLine,
          statusLabel: statusText,
          statusBucket: bucket,
          material: p.listingCategory ?? 'Scrap',
          weightKg: p.actualWeightKg,
          weightIsVerified: p.actualWeightKg != null,
          amountInr: p.totalPayoutInr,
          amountStatusLabel: isDone
              ? 'Confirmed'
              : (isCollected
                    ? 'Collected — Awaiting Handover'
                    : (isCancelled
                          ? 'Status: ${lower.toUpperCase()}'
                          : 'Pending')),
          amountColor: isDone
              ? AppColors.primary
              : (isCollected
                    ? AppColors.warning
                    : (isCancelled
                          ? AppColors.error
                          : AppColors.textSecondary)),
          timestamp: ts,
          linkedPassportCode:
              _findPassportForPickup(p.id) ??
              _findPassportForListing(p.listingId),
          sourcePickupId: p.id,
          sourceListingId: p.listingId,
          onTap: () => _openScreen(const PickupsScreen()),
        ),
      );
    }

    for (final l in _listings) {
      final bucket = l.status == ListingStatus.completed
          ? _HistoryStatusFilter.completed
          : l.status == ListingStatus.cancelled
          ? _HistoryStatusFilter.cancelledOrRejected
          : _HistoryStatusFilter.pending;

      entries.add(
        _TimelineEntry(
          id: 'lst_${l.id}',
          kind: _TimelineKind.listing,
          title: l.title,
          subtitle:
              '${l.category} • Condition: ${l.condition}${l.area != null ? ' • ${l.area}' : ''}',
          statusLabel: l.status.displayLabel.toUpperCase(),
          statusBucket: bucket,
          material: l.category,
          weightKg: l.estimatedWeightKg,
          weightIsVerified: false,
          timestamp: l.updatedAt ?? l.createdAt ?? fallbackEpoch,
          linkedPassportCode: _findPassportForListing(l.id),
          sourceListingId: l.id,
          onTap: () => _openScreen(const WasteListingsScreen()),
        ),
      );
    }

    for (final pp in _passports) {
      final stage = pp.currentStage.toLowerCase();
      final bucket = stage == 'completed' || stage == 'recycled'
          ? _HistoryStatusFilter.completed
          : pp.isExpired
          ? _HistoryStatusFilter.cancelledOrRejected
          : _HistoryStatusFilter.pending;

      entries.add(
        _TimelineEntry(
          id: 'pp_${pp.id}',
          kind: _TimelineKind.scrapDna,
          title: 'ScrapDNA ${pp.passportCode}',
          subtitle:
              'Stage: ${pp.currentStage} • ${pp.signatureValid ? 'HMAC Valid' : 'Signature Unverified'} • ${pp.events.length} event(s)',
          statusLabel: pp.verificationStatus.toUpperCase(),
          statusBucket: bucket,
          material: pp.materialCategory,
          weightKg: pp.weightKg,
          weightIsVerified: pp.verificationStatus != 'unverified',
          timestamp: pp.events.isNotEmpty
              ? (pp.events.last.createdAt ?? pp.createdAt ?? fallbackEpoch)
              : (pp.createdAt ?? fallbackEpoch),
          linkedPassportCode: pp.passportCode,
          onTap: () =>
              _openScreen(ScrapDnaScreen(initialPassportCode: pp.passportCode)),
        ),
      );
    }

    entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return entries;
  }

  List<_TimelineEntry> get _filteredTimelineEntries {
    return _allTimelineEntries.where((entry) {
      if (_typeFilter == _HistoryTypeFilter.pickups &&
          entry.kind != _TimelineKind.pickup) {
        return false;
      }
      if (_typeFilter == _HistoryTypeFilter.listings &&
          entry.kind != _TimelineKind.listing) {
        return false;
      }
      if (_typeFilter == _HistoryTypeFilter.transactions &&
          entry.kind != _TimelineKind.transaction) {
        return false;
      }
      if (_typeFilter == _HistoryTypeFilter.scrapDna &&
          entry.kind != _TimelineKind.scrapDna) {
        return false;
      }
      if (_statusFilter != _HistoryStatusFilter.all &&
          entry.statusBucket != _statusFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final haystack = [
          entry.title,
          entry.subtitle,
          entry.material,
          entry.statusLabel,
          entry.linkedPassportCode ?? '',
        ].join(' ').toLowerCase();
        if (!haystack.contains(_searchQuery)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.of(context).push(PageTransitions.slideFadeRoute(screen));
    if (mounted && AuthService.instance.isAuthenticated) {
      await _loadAll();
    }
  }

  String _formatDate(DateTime dt) {
    if (dt.millisecondsSinceEpoch == 0) return 'Date unavailable';
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final isAuthenticated = AuthService.instance.isAuthenticated;

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Recycling History & Impact'),
        actions: [
          if (Navigator.of(context).canPop())
            IconButton(
              tooltip: 'Back to Household Dashboard',
              icon: const Icon(Icons.home_outlined),
              onPressed: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          if (isAuthenticated)
            IconButton(
              tooltip: 'Refresh History',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _isLoading ? null : _loadAll,
            ),
        ],
      ),
      body: SafeArea(
        child: !isAuthenticated
            ? _buildGuestPrompt(context)
            : _isLoading &&
                  _listings.isEmpty &&
                  _pickups.isEmpty &&
                  _transactions.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(AppConstants.spacingLg),
                child: ResponsivePageContainer(
                  desktopMaxWidth: AppConstants.desktopMaxWidth,
                  child: SkeletonCardList(itemCount: 4, cardHeight: 112),
                ),
              )
            : _error != null
            ? _buildErrorState()
            : RefreshIndicator(
                onRefresh: _loadAll,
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
                        if (_isLoading) ...[
                          const LinearProgressIndicator(minHeight: 3),
                          const SizedBox(height: 12),
                        ],
                        FadeSlideEntrance(child: _buildHeaderBanner()),
                        const SizedBox(height: 16),
                        FadeSlideEntrance(
                          delay: const Duration(milliseconds: 50),
                          child: _buildImpactKpiGrid(),
                        ),
                        if (_substantiatedCo2Summary != null) ...[
                          const SizedBox(height: 12),
                          _buildMethodologyBanner(_substantiatedCo2Summary!),
                        ],
                        const SizedBox(height: 20),
                        ResponsiveSplitView(
                          primaryFlex: 7,
                          secondaryFlex: 5,
                          splitMinWidth: 960,
                          gap: 20,
                          primary: _buildTimelinePanel(),
                          secondary: _buildInsightsSidebar(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
      ),
    );
  }

  Widget _buildGuestPrompt(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.history_toggle_off_rounded,
                  size: 48,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  'Sign In to View Recycling History',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Personal recycling timelines, verified weights, settlement history, and ScrapDNA records are protected for signed-in Household accounts.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pushReplacement(
                    PageTransitions.fadeRoute(const LoginScreen()),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Go to Sign In'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppCard(
            borderSide: BorderSide(
              color: AppColors.error.withValues(alpha: 0.45),
            ),
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  color: AppColors.error,
                  size: 42,
                ),
                const SizedBox(height: 12),
                Text(
                  'Unable to Load Recycling History',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: _loadAll,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBanner() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.timeline_rounded,
              color: AppColors.accent,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Household Recycling Timeline & Verified Impact',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).sectionHeading,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'All weights, settlements, pickup transitions, and ScrapDNA records come directly from your persisted household account.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: Colors.white,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImpactKpiGrid() {
    return ResponsiveGrid(
      mobileColumns: 1,
      tabletColumns: 2,
      desktopColumns: 4,
      spacing: 12,
      runSpacing: 12,
      children: [
        _ImpactKpiCard(
          title: 'Verified Recycled Weight',
          value: '${_totalVerifiedWeightKg.toStringAsFixed(1)} kg',
          subtitle:
              '${_transactions.length} weighed settlement(s) (independent of payout status)',
          badgeText: 'VERIFIED',
          badgeColor: AppColors.success,
          icon: Icons.scale_rounded,
        ),
        _ImpactKpiCard(
          title: 'Confirmed Earnings',
          value: 'INR ${_confirmedEarningsInr.toStringAsFixed(2)}',
          subtitle: _buildEarningsSubtitle(),
          badgeText: _confirmedEarningsInr > 0
              ? (_unconfirmedRecordedInr > 0
                    ? 'CONFIRMED + RECORDED'
                    : 'CONFIRMED')
              : (_unconfirmedRecordedInr > 0
                    ? 'RECORDED ONLY'
                    : (_otherStatusTxCount > 0 ? 'OTHER STATUS' : 'NONE')),
          badgeColor: _confirmedEarningsInr > 0
              ? AppColors.primary
              : (_unconfirmedRecordedInr > 0
                    ? AppColors.warning
                    : AppColors.textSecondary),
          icon: Icons.payments_outlined,
        ),
        _ImpactKpiCard(
          title: 'Pickups Summary',
          value: '$_completedPickupsCount Completed',
          subtitle:
              '$_pendingPickupsCount pending • $_awaitingHandoverCount awaiting handover • $_cancelledOrRejectedPickupsCount cancelled/rejected',
          badgeText: 'LIVE STATUS',
          badgeColor: const Color(0xFF5E35B1),
          icon: Icons.local_shipping_outlined,
        ),
        _ImpactKpiCard(
          title: 'Listed Scrap (Unweighed)',
          value: '${_estimatedOpenWeightKg.toStringAsFixed(1)} kg',
          subtitle:
              '${_listings.length} total listing(s) • ${_passports.length} ScrapDNA',
          badgeText: 'ESTIMATED',
          badgeColor: AppColors.warning,
          icon: Icons.inventory_2_outlined,
        ),
      ],
    );
  }

  Widget _buildMethodologyBanner(AnalyticsSummaryModel summary) {
    return AppCard(
      backgroundColor: AppColors.secondaryLight.withValues(alpha: 0.45),
      borderSide: const BorderSide(color: AppColors.accent),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.eco_outlined, color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estimated CO₂e Avoidance: ${summary.estimatedCo2SavedKg.toStringAsFixed(2)} kg (Estimate)',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Factor: ${summary.co2FactorKgPerKg} kg CO₂e/kg verified weight • ${summary.co2MethodologyNote}',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelinePanel() {
    final filtered = _filteredTimelineEntries;
    final hasAnyData = _allTimelineEntries.isNotEmpty;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Chronological Activity Timeline',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                '${filtered.length} item(s)',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchCtrl,
            decoration: const InputDecoration(
              hintText:
                  'Search material, title, transaction ref, or ScrapDNA...',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildTypeChip('All', _HistoryTypeFilter.all),
                _buildTypeChip('Pickups', _HistoryTypeFilter.pickups),
                _buildTypeChip('Listings', _HistoryTypeFilter.listings),
                _buildTypeChip('Transactions', _HistoryTypeFilter.transactions),
                _buildTypeChip('ScrapDNA', _HistoryTypeFilter.scrapDna),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildStatusChip('All Statuses', _HistoryStatusFilter.all),
                _buildStatusChip('Completed', _HistoryStatusFilter.completed),
                _buildStatusChip(
                  'Pending / Active',
                  _HistoryStatusFilter.pending,
                ),
                _buildStatusChip(
                  'Cancelled / Rejected',
                  _HistoryStatusFilter.cancelledOrRejected,
                ),
              ],
            ),
          ),
          const Divider(height: 22),
          if (!hasAnyData)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  const Icon(
                    Icons.recycling_outlined,
                    size: 44,
                    color: AppColors.textTertiary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No recycling activity recorded yet',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).cardHeading,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Post a scrap listing, complete a pickup, or issue a ScrapDNA passport to build your verified household history.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () => _openScreen(const WasteListingsScreen()),
                    icon: const Icon(Icons.add_box_outlined, size: 18),
                    label: const Text('Create Scrap Listing'),
                  ),
                ],
              ),
            )
          else if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No history items match the selected filter or search.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            ...filtered.map(_buildTimelineRow),
        ],
      ),
    );
  }

  Widget _buildTypeChip(String label, _HistoryTypeFilter value) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _typeFilter == value,
        onSelected: (_) => setState(() => _typeFilter = value),
      ),
    );
  }

  Widget _buildStatusChip(String label, _HistoryStatusFilter value) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        label: Text(label),
        selected: _statusFilter == value,
        onSelected: (_) => setState(() => _statusFilter = value),
      ),
    );
  }

  Widget _buildTimelineRow(_TimelineEntry entry) {
    final IconData icon;
    final Color iconColor;
    switch (entry.kind) {
      case _TimelineKind.transaction:
        icon = Icons.payments_outlined;
        iconColor = AppColors.primary;
      case _TimelineKind.pickup:
        icon = Icons.local_shipping_outlined;
        iconColor = const Color(0xFF5E35B1);
      case _TimelineKind.listing:
        icon = Icons.inventory_2_outlined;
        iconColor = const Color(0xFF00796B);
      case _TimelineKind.scrapDna:
        icon = Icons.qr_code_2_rounded;
        iconColor = const Color(0xFF00838F);
    }

    final Color statusColor =
        entry.statusBucket == _HistoryStatusFilter.completed
        ? AppColors.success
        : entry.statusBucket == _HistoryStatusFilter.cancelledOrRejected
        ? AppColors.error
        : AppColors.warning;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: entry.onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, size: 19, color: iconColor),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            entry.subtitle,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _PillTag(label: entry.statusLabel, color: statusColor),
                    if (entry.weightKg != null)
                      _PillTag(
                        label:
                            '${entry.weightKg!.toStringAsFixed(1)} kg (${entry.weightIsVerified ? 'Verified' : 'Estimated'})',
                        color: entry.weightIsVerified
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                    if (entry.amountInr != null)
                      _PillTag(
                        label:
                            'INR ${entry.amountInr!.toStringAsFixed(2)} (${entry.amountStatusLabel ?? 'Pending'})',
                        color: entry.amountColor ?? AppColors.textSecondary,
                      ),
                    if (entry.linkedPassportCode != null &&
                        entry.kind != _TimelineKind.scrapDna)
                      ActionChip(
                        avatar: const Icon(Icons.qr_code_2_rounded, size: 15),
                        label: Text(entry.linkedPassportCode!),
                        onPressed: () => _openScreen(
                          ScrapDnaScreen(
                            initialPassportCode: entry.linkedPassportCode,
                          ),
                        ),
                      ),
                    Text(
                      _formatDate(entry.timestamp),
                      style: TextStyle(
                        fontSize: AppTypography.of(context).caption,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInsightsSidebar() {
    final breakdown = _materialBreakdown;
    final totalKg = _totalVerifiedWeightKg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Material-Wise Verified Breakdown',
                style: TextStyle(
                  fontSize: AppTypography.of(context).cardHeading,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Verified weighments paired with separately tracked confirmed payouts and unconfirmed recorded settlements.',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              if (breakdown.isEmpty)
                Text(
                  'No verified material weights recorded yet.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                )
              else
                ...breakdown.map((row) {
                  final fraction = totalKg > 0
                      ? (row.verifiedWeightKg / totalKg).clamp(0.0, 1.0)
                      : 0.0;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${row.material} (${row.transactionCount} tx)',
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).body,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${row.verifiedWeightKg.toStringAsFixed(1)} kg verified',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                                fontWeight: FontWeight.bold,
                                color: AppColors.success,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _buildMaterialBreakdownAmountLine(row),
                          style: TextStyle(
                            fontSize: AppTypography.of(context).caption,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: fraction,
                            minHeight: 7,
                            backgroundColor: AppColors.surfaceVariant,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'ScrapDNA Material Passports',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _openScreen(const ScrapDnaScreen()),
                    child: const Text('Open Scanner'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_passports.isEmpty)
                Text(
                  'No ScrapDNA passports linked to your household account yet.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                )
              else
                ..._passports
                    .take(5)
                    .map(
                      (pp) => Material(
                        color: Colors.transparent,
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.qr_code_2_rounded,
                            color: Color(0xFF00838F),
                          ),
                          title: Text(
                            '${pp.passportCode} • ${pp.materialCategory}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${pp.weightKg.toStringAsFixed(1)} ${pp.unit} • Stage: ${pp.currentStage}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                          ),
                          onTap: () => _openScreen(
                            ScrapDnaScreen(
                              initialPassportCode: pp.passportCode,
                            ),
                          ),
                        ),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImpactKpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final String badgeText;
  final Color badgeColor;
  final IconData icon;

  const _ImpactKpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.badgeText,
    required this.badgeColor,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: badgeColor),
                  const SizedBox(width: 6),
                  Flexible(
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).statusChip,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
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
              value,
              style: TextStyle(
                fontSize: AppTypography.of(context).kpiValue,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 4),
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

class _PillTag extends StatelessWidget {
  final String label;
  final Color color;

  const _PillTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppTypography.of(context).statusChip,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
