import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/listing_model.dart';
import '../../models/location_model.dart';
import '../../models/payment_receipt_models.dart';
import '../../models/route_trip_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../services/listing_service.dart';
import '../../services/payment_service.dart';
import '../../services/route_trip_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/maps/kabadi_map_view.dart';
import '../../widgets/payments/payment_settlement_dialog.dart';
import '../../widgets/payments/payment_status_badge.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';

/// Full pickup lifecycle state machine, handover verification & settlements screen.
class PickupsScreen extends StatefulWidget {
  final EcosystemService? ecosystemService;
  final RouteTripService? routeTripService;
  final PaymentService? paymentService;

  const PickupsScreen({
    super.key,
    this.ecosystemService,
    this.routeTripService,
    this.paymentService,
  });

  @override
  State<PickupsScreen> createState() => _PickupsScreenState();
}

class _PickupsScreenState extends State<PickupsScreen> {
  static const Set<String> _cancellableStatuses = {
    'requested',
    'assigned',
    'accepted',
    'scheduled',
  };

  EcosystemService get _service =>
      widget.ecosystemService ?? EcosystemService.instance;

  RouteTripService get _routeTripService =>
      widget.routeTripService ?? RouteTripService.instance;

  PaymentService get _paymentService =>
      widget.paymentService ?? PaymentService.instance;

  List<PickupRequestModel> _pickups = [];
  List<TransactionModel> _transactions = [];
  List<PaymentOrderModel> _paymentOrders = [];
  final Set<String> _busyPickupIds = {};
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadAll();
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchPickups(),
        _service.fetchTransactions(),
        _paymentService.listMyOrders().catchError((_) => <PaymentOrderModel>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _pickups = results[0] as List<PickupRequestModel>;
        _transactions = results[1] as List<TransactionModel>;
        _paymentOrders = results[2] as List<PaymentOrderModel>;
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

  Future<void> _runAction(
    String pickupId,
    Future<PickupRequestModel> Function() action,
  ) async {
    if (_busyPickupIds.contains(pickupId)) return;
    setState(() => _busyPickupIds.add(pickupId));
    try {
      await action();
      await _loadAll();
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) {
        setState(() => _busyPickupIds.remove(pickupId));
      }
    }
  }

  Future<void> _openPickupLocationDialog(PickupRequestModel pickup) async {
    WasteListingModel? listing;
    String? err;
    try {
      listing = await ListingService.instance.fetchListingById(pickup.listingId);
    } on ListingException catch (e) {
      err = e.message;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: pickup.listingTitle ?? 'Pickup Location',
        maxWidth: 640,
        content: err != null
            ? Text(err, style: const TextStyle(color: AppColors.error))
            : listing == null || !listing.hasRenderableCoordinates
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'No GPS coordinates are saved on this pickup listing yet.',
                  ),
                  if (listing?.addressLine != null &&
                      listing!.addressLine!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Address: ${listing.addressLine}'),
                  ],
                  if (listing?.area != null || listing?.city != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Area: ${[listing?.area, listing?.city].whereType<String>().where((s) => s.isNotEmpty).join(', ')}',
                    ),
                  ],
                ],
              )
            : KabadiMapView(
                height: 300,
                markers: [listing.toMapMarkerData(roleTag: 'pickup')],
              ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openTripTrackingDialog(PickupRequestModel pickup) async {
    Future<HouseholdPickupTrackingModel> futureTracking = _routeTripService
        .fetchHouseholdPickupTracking(pickup.id);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ResponsiveDialog(
          title: 'Live Collector Trip Status',
          maxWidth: 620,
          content: FutureBuilder<HouseholdPickupTrackingModel>(
            future: futureTracking,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Text(
                  'Unable to load trip status: ${snapshot.error}',
                  style: const TextStyle(color: AppColors.error),
                );
              }
              final tracking = snapshot.data;
              if (tracking == null) {
                return const Text('Trip status is currently unavailable.');
              }
              final marker = tracking.toApproxMapMarkerData();
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        label: Text(
                          tracking.trackingStatus.toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: tracking.trackingStatus == 'approaching'
                            ? AppColors.warning.withValues(alpha: 0.16)
                            : AppColors.primary.withValues(alpha: 0.12),
                      ),
                      if (tracking.approxDistanceKm != null)
                        Text(
                          '~${tracking.approxDistanceKm!.toStringAsFixed(1)} km away',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tracking.lastUpdatedAt != null
                        ? 'Last updated: ${tracking.lastUpdatedAt!.toLocal()}'
                        : 'Collector has not started an active GPS trip for this pickup yet.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Text(
                      tracking.privacyNote,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  if (marker != null) ...[
                    const SizedBox(height: 12),
                    KabadiMapView(
                      height: 240,
                      markers: <KabadiMapMarkerData>[marker],
                    ),
                  ],
                ],
              );
            },
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                setDialogState(() {
                  futureTracking = _routeTripService
                      .fetchHouseholdPickupTracking(pickup.id);
                });
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh Status'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _scheduleDialog(PickupRequestModel pickup) async {
    final slotCtrl = TextEditingController(
      text: pickup.scheduledWindow ?? 'Tomorrow 10:00 AM - 12:00 PM',
    );
    final scheduledSlot = await showDialog<String>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Schedule Pickup Window',
        disposeOnUnmount: [slotCtrl],
        content: TextField(
          controller: slotCtrl,
          decoration: const InputDecoration(
            labelText: 'Confirmed Date & Window',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(slotCtrl.text.trim()),
            child: const Text('Confirm Schedule'),
          ),
        ],
      ),
    );
    if (scheduledSlot != null && scheduledSlot.length >= 3) {
      await _runAction(
        pickup.id,
        () => _service.schedulePickup(
          pickup.id,
          scheduledFor: scheduledSlot,
        ),
      );
    }
  }

  PaymentOrderModel? _latestOrderForTx(String? txId) {
    if (txId == null) return null;
    for (final o in _paymentOrders) {
      if (o.transactionId == txId) return o;
    }
    return null;
  }

  Future<void> _initiateHouseholdPayment(
    PickupRequestModel p,
    TransactionModel tx,
  ) async {
    final res = await showPaymentSettlementDialog(
      context,
      settlementType: 'pickup_transaction',
      transactionId: tx.id,
      payerLabel: 'Collector (Payer)',
      payeeLabel: 'Household (Payee)',
      maxAmountInr: tx.totalAmountInr,
      allowPartialAmount: false,
      paymentService: _paymentService,
    );
    if (res != null && mounted) {
      await _loadAll();
    }
  }

  Future<void> _confirmManualReceiptDialog(PaymentOrderModel order) async {
    final res = await showManualPaymentConfirmDialog(
      context,
      order: order,
      paymentService: _paymentService,
    );
    if (res != null && mounted) {
      await _loadAll();
    }
  }

  Future<void> _openPickupReceiptsSheet(PickupRequestModel p) async {
    try {
      final DigitalReceiptModel receipt;
      if (p.transaction != null) {
        receipt = await _paymentService.issueTransactionPaymentReceipt(
          p.transaction!.id,
        );
      } else if (p.actualWeightKg != null) {
        receipt = await _paymentService.issueWeighmentReceipt(p.id);
      } else {
        receipt = await _paymentService.issuePickupReceipt(p.id);
      }
      if (!mounted) return;
      await showDigitalReceiptDialog(
        context,
        receipt,
        paymentService: _paymentService,
      );
    } on PaymentApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _collectDialog(PickupRequestModel pickup) async {
    final weightCtrl = TextEditingController();
    final rateCtrl = TextEditingController(
      text: pickup.agreedRatePerKg?.toStringAsFixed(2) ?? '',
    );
    final submission = await showDialog<({String weight, String rate})>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Record Verified Weight & Collect',
        disposeOnUnmount: [weightCtrl, rateCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: weightCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Measured Weight (kg)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: rateCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Agreed Rate (INR/kg)',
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
              weight: weightCtrl.text.trim(),
              rate: rateCtrl.text.trim(),
            )),
            child: const Text('Record Collection'),
          ),
        ],
      ),
    );

    if (submission == null || !mounted) return;
    final weight = double.tryParse(submission.weight);
    final rate = double.tryParse(submission.rate);
    if (weight == null || weight <= 0 || rate == null || rate < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter a valid positive weight and non-negative rate.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    await _runAction(
      pickup.id,
      () => _service.completePickup(
        pickupId: pickup.id,
        actualWeightKg: weight,
        ratePerKg: rate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isAuthenticated = AuthService.instance.isAuthenticated;
    final isCollector =
        user != null &&
        (user.role == UserRole.kabadiwala || user.role == UserRole.admin);

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Pickups & Settlements'),
        actions: [
          if (Navigator.of(context).canPop())
            IconButton(
              icon: const Icon(Icons.home_outlined),
              tooltip: 'Back to Dashboard',
              onPressed: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          if (isAuthenticated)
            IconButton(
              onPressed: _isLoading ? null : _loadAll,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: !isAuthenticated
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppConstants.spacingLg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        size: 48,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Sign in to view pickup requests and verified transactions.',
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pushReplacement(
                          PageTransitions.fadeRoute(const LoginScreen()),
                        ),
                        child: const Text('Go to Sign In'),
                      ),
                    ],
                  ),
                ),
              )
            : _isLoading
            ? const Padding(
                padding: EdgeInsets.all(AppConstants.spacingLg),
                child: ResponsivePageContainer(
                  desktopMaxWidth: AppConstants.desktopMaxWidth,
                  child: SkeletonCardList(itemCount: 3, cardHeight: 112),
                ),
              )
            : _error != null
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
                          onPressed: _loadAll,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : RefreshIndicator(
                onRefresh: _loadAll,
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
                      desktopMaxWidth: AppConstants.desktopMaxWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Pickup Requests (${_pickups.length})',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 10),
                          if (_pickups.isEmpty)
                            const AppCard(
                              child: Text('No pickup requests recorded yet.'),
                            )
                          else
                            ResponsiveGrid(
                              mobileColumns: 1,
                              tabletColumns: 2,
                              desktopColumns: 2,
                              children: _pickups.asMap().entries.map((entry) {
                                final idx = entry.key;
                                final p = entry.value;
                                final isHouseholdOwner =
                                    user != null && p.householdId == user.id;
                                final shortId = p.id.substring(
                                  0,
                                  p.id.length > 8 ? 8 : p.id.length,
                                );
                                return FadeSlideEntrance(
                                  delay: Duration(
                                    milliseconds: (idx < 6 ? idx : 5) * 40,
                                  ),
                                  child: AppCard(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                p.listingTitle ??
                                                    'Pickup $shortId',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppColors.primary
                                                    .withValues(alpha: 0.1),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                p.status,
                                                style: TextStyle(
                                                  fontSize: AppTypography.of(
                                                    context,
                                                  ).statusChip,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        if (p.listingCategory != null)
                                          Text('Material: ${p.listingCategory}'),
                                        if (p.scheduledFor != null ||
                                            p.scheduledWindow != null)
                                          Text(
                                            'Schedule: ${p.scheduledFor ?? p.scheduledWindow}',
                                          ),
                                        if (p.totalPayoutInr != null)
                                          Text(
                                            'Measured: ${p.actualWeightKg?.toStringAsFixed(1)} kg • INR ${p.totalPayoutInr!.toStringAsFixed(2)}',
                                            style: const TextStyle(
                                              color: AppColors.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        if (p.transaction != null) ...[
                                          const SizedBox(height: 6),
                                          const Text(
                                            'Direction: Collector → Household',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          PaymentStatusBadge(
                                            status: _latestOrderForTx(p.transaction!.id)?.paymentStatus ??
                                                p.transaction!.paymentStatus,
                                            signatureStatus: _latestOrderForTx(p.transaction!.id)
                                                ?.signatureVerificationStatus,
                                          ),
                                        ],
                                        if (p.status == 'collected' &&
                                            !p.householdHandoverConfirmed)
                                        Text(
                                          'Awaiting Household Handover Confirmation',
                                          style: TextStyle(
                                            color: AppColors.warning,
                                            fontSize: AppTypography.of(
                                              context,
                                            ).secondary,
                                          ),
                                        ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          if (isCollector &&
                                              (p.status == 'requested' ||
                                                  p.status == 'assigned'))
                                            ElevatedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .acceptPickup(p.id),
                                                    ),
                                              child: const Text(
                                                'Accept Pickup',
                                              ),
                                            ),
                                          if (isCollector &&
                                              (p.status == 'assigned' ||
                                                  p.status == 'accepted'))
                                            TextButton(
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .rejectPickup(p.id),
                                                    ),
                                              child: const Text('Reject'),
                                            ),
                                          if ((isCollector ||
                                                  isHouseholdOwner) &&
                                              p.status == 'accepted')
                                            OutlinedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _scheduleDialog(p),
                                              child: const Text('Schedule'),
                                            ),
                                          if (isCollector &&
                                              (p.status == 'assigned' ||
                                                  p.status == 'accepted' ||
                                                  p.status == 'scheduled'))
                                            OutlinedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .startPickup(p.id),
                                                    ),
                                              child: const Text('Start'),
                                            ),
                                          if (isCollector &&
                                              (p.status == 'assigned' ||
                                                  p.status == 'accepted' ||
                                                  p.status == 'scheduled' ||
                                                  p.status == 'in_progress'))
                                            ElevatedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _collectDialog(p),
                                              child: const Text(
                                                'Weigh & Collect',
                                              ),
                                            ),
                                          if ((isHouseholdOwner ||
                                                  user?.role ==
                                                      UserRole.admin) &&
                                              p.status == 'collected' &&
                                              !p.householdHandoverConfirmed)
                                            ElevatedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .confirmPickupHandover(
                                                            p.id,
                                                          ),
                                                    ),
                                              child: const Text(
                                                'Confirm Handover',
                                              ),
                                            ),
                                          if ((isCollector ||
                                                  isHouseholdOwner ||
                                                  user?.role ==
                                                      UserRole.admin) &&
                                              p.status != 'cancelled' &&
                                              p.status != 'rejected')
                                            OutlinedButton.icon(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed: () =>
                                                  _openPickupLocationDialog(p),
                                              icon: const Icon(
                                                Icons.map_outlined,
                                                size: 16,
                                              ),
                                              label: const Text(
                                                'Pickup Location',
                                              ),
                                            ),
                                          if ((isHouseholdOwner ||
                                                  user?.role ==
                                                      UserRole.admin) &&
                                              p.status != 'cancelled' &&
                                              p.status != 'rejected')
                                            OutlinedButton.icon(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed: () =>
                                                  _openTripTrackingDialog(p),
                                              icon: const Icon(
                                                Icons.near_me_outlined,
                                                size: 16,
                                              ),
                                              label: const Text(
                                                'Live Trip Status',
                                              ),
                                            ),
                                          if (p.status != 'cancelled' &&
                                              p.status != 'rejected')
                                            OutlinedButton.icon(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed: () =>
                                                  Navigator.of(context).push(
                                                    PageTransitions.slideFadeRoute(
                                                      ScrapDnaScreen(
                                                        initialSourceType:
                                                            'pickup',
                                                        initialSourceId: p.id,
                                                      ),
                                                    ),
                                                  ),
                                              icon: const Icon(
                                                Icons.qr_code_2_rounded,
                                                size: 16,
                                              ),
                                              label: const Text('ScrapDNA'),
                                            ),
                                          if (p.transaction != null &&
                                              (isCollector || user?.role == UserRole.admin) &&
                                              p.transaction!.paymentStatus.toLowerCase() != 'confirmed' &&
                                              !(_latestOrderForTx(p.transaction!.id)?.isFinalized ?? false) &&
                                              !(_latestOrderForTx(p.transaction!.id)?.isPendingConfirmation ?? false))
                                            ElevatedButton.icon(
                                              style: AdaptiveButtonStyles.inlinePrimary,
                                              onPressed: () => _initiateHouseholdPayment(
                                                p,
                                                p.transaction!,
                                              ),
                                              icon: const Icon(Icons.payments_outlined, size: 16),
                                              label: const Text('Pay Household'),
                                            ),
                                          if (p.transaction != null &&
                                              (isHouseholdOwner || user?.role == UserRole.admin) &&
                                              _latestOrderForTx(p.transaction!.id)?.isPendingConfirmation == true)
                                            ElevatedButton.icon(
                                              style: AdaptiveButtonStyles.inlinePrimary,
                                              onPressed: () => _confirmManualReceiptDialog(
                                                _latestOrderForTx(p.transaction!.id)!,
                                              ),
                                              icon: const Icon(Icons.verified_outlined, size: 16),
                                              label: const Text('Confirm Payment Receipt'),
                                            ),
                                          if (p.status != 'cancelled' &&
                                              p.status != 'rejected')
                                            OutlinedButton.icon(
                                              style: AdaptiveButtonStyles.inlineOutlined,
                                              onPressed: () => _openPickupReceiptsSheet(p),
                                              icon: const Icon(Icons.receipt_long_outlined, size: 16),
                                              label: const Text('Receipt'),
                                            ),
                                          if (isHouseholdOwner ||
                                              isCollector ||
                                              user?.role == UserRole.admin)
                                            OutlinedButton.icon(
                                              style: AdaptiveButtonStyles.inlineOutlined,
                                              onPressed: () => showCreateDisputeDialog(
                                                context,
                                                subjectType: p.transaction != null
                                                    ? 'transaction'
                                                    : 'pickup',
                                                subjectId: p.transaction?.id ?? p.id,
                                                prefillTitle:
                                                    'Issue on pickup ${p.listingTitle ?? shortId}',
                                              ),
                                              icon: const Icon(
                                                Icons.report_problem_outlined,
                                                size: 16,
                                              ),
                                              label: const Text('Report Issue'),
                                            ),
                                          if ((isHouseholdOwner ||
                                                  user?.role ==
                                                      UserRole.admin) &&
                                              _cancellableStatuses.contains(
                                                p.status,
                                              ))
                                            TextButton(
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .cancelPickup(p.id),
                                                    ),
                                              child: const Text(
                                                'Cancel',
                                                style: TextStyle(
                                                  color: AppColors.error,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (p.statusHistory.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          'History: ${p.statusHistory.map((h) => h.toStatus).join(' -> ')}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        const SizedBox(height: 20),
                        Text(
                          'Verified Transactions (${_transactions.length})',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_transactions.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Total Settled Value: ₹${_transactions.fold<double>(0.0, (sum, tx) => sum + tx.totalAmountInr).toStringAsFixed(2)}',
                            style: TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                              fontSize: AppTypography.of(context).secondary,
                            ),
                          ),
                        ],
                          const SizedBox(height: 10),
                          if (_transactions.isEmpty)
                            const AppCard(
                              child: Text(
                                'No completed settlements recorded yet.',
                              ),
                            )
                          else if (ScreenSize.of(context) == ScreenSize.desktop)
                            DesktopDataTableCard(
                              columns: const [
                                DataColumn(label: Text('Material')),
                                DataColumn(label: Text('Weight')),
                                DataColumn(label: Text('Reference')),
                                DataColumn(label: Text('Status')),
                                DataColumn(label: Text('Amount (INR)')),
                              ],
                              rows: _transactions
                                  .map(
                                    (tx) => DataRow(
                                      cells: [
                                        DataCell(Text(tx.materialCategory)),
                                        DataCell(
                                          Text(
                                            '${tx.verifiedWeightKg.toStringAsFixed(1)} kg',
                                          ),
                                        ),
                                        DataCell(
                                          Text(tx.referenceCode ?? tx.id),
                                        ),
                                        DataCell(Text(tx.paymentStatus)),
                                        DataCell(
                                          Text(
                                            'INR ${tx.totalAmountInr.toStringAsFixed(2)}',
                                            style: const TextStyle(
                                              color: AppColors.primary,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                  .toList(),
                            )
                          else
                            ..._transactions.asMap().entries.map((entry) {
                              final tx = entry.value;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: AppCard(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${tx.materialCategory} • ${tx.verifiedWeightKg.toStringAsFixed(1)} kg',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'Ref: ${tx.referenceCode ?? tx.id}',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                            ),
                                            const SizedBox(height: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppColors.primary
                                                    .withValues(alpha: 0.1),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                tx.paymentStatus.toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: AppTypography.of(
                                                    context,
                                                  ).statusChip,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        'INR ${tx.totalAmountInr.toStringAsFixed(2)}',
                                        style: TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: AppTypography.of(
                                            context,
                                          ).body,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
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
}
