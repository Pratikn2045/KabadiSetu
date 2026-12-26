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
import '../../widgets/app_card.dart';
import '../../widgets/payments/payment_settlement_dialog.dart';
import '../../widgets/payments/payment_status_badge.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../../widgets/responsive_layout.dart';

/// Role-aware Direct Payments, Confirmations & Digital Receipts workspace.
///
/// Surfaces real payer-to-payee orders (`Collector -> Household` and
/// `Recycler -> Collector`), payable awarded auctions / completed pickups,
/// counterpart confirmation actions, and HMAC-signed digital receipts.
class PaymentsScreen extends StatefulWidget {
  final PaymentService? paymentService;
  final AuctionService? auctionService;
  final EcosystemService? ecosystemService;
  final int initialTab;

  const PaymentsScreen({
    super.key,
    this.paymentService,
    this.auctionService,
    this.ecosystemService,
    this.initialTab = 0,
  });

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  PaymentService get _paymentService =>
      widget.paymentService ?? PaymentService.instance;
  AuctionService get _auctionService =>
      widget.auctionService ?? AuctionService.instance;
  EcosystemService get _ecosystemService =>
      widget.ecosystemService ?? EcosystemService.instance;

  bool _loading = false;
  String? _error;

  GatewayCapabilitiesModel? _caps;
  List<PaymentOrderModel> _orders = const [];
  List<DigitalReceiptModel> _receipts = const [];
  MyAwardsSummaryModel? _awards;
  List<PickupRequestModel> _pickups = const [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    if (AuthService.instance.isAuthenticated) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  UserModel? get _user => AuthService.instance.currentUser;

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _paymentService
            .fetchCapabilities()
            .then<GatewayCapabilitiesModel?>((v) => v)
            .catchError((_) => null),
        _paymentService.listMyOrders(),
        _paymentService
            .listReceipts()
            .catchError((_) => <DigitalReceiptModel>[]),
        _auctionService
            .fetchMyAwards()
            .then<MyAwardsSummaryModel?>((v) => v)
            .catchError((_) => null),
        _ecosystemService
            .fetchPickups()
            .catchError((_) => <PickupRequestModel>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _caps = results[0] as GatewayCapabilitiesModel?;
        _orders = results[1] as List<PaymentOrderModel>;
        _receipts = results[2] as List<DigitalReceiptModel>;
        _awards = results[3] as MyAwardsSummaryModel?;
        _pickups = results[4] as List<PickupRequestModel>;
        _loading = false;
      });
    } on PaymentApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load payment records: $e';
        _loading = false;
      });
    }
  }

  void _showSnack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : AppColors.primary,
      ),
    );
  }

  List<AuctionAwardModel> get _payableAwards {
    final won = _awards?.recyclerAwards ?? const <AuctionAwardModel>[];
    return won.where((a) => a.paymentStatus != 'paid').toList();
  }

  List<PickupRequestModel> get _payablePickups {
    if (_user?.role != UserRole.kabadiwala) return const [];
    return _pickups.where((p) {
      final tx = p.transaction;
      if (tx == null) return false;
      final s = tx.paymentStatus.toLowerCase();
      return s != 'counterparty_confirmed' &&
          s != 'gateway_verified' &&
          s != 'verified' &&
          s != 'paid' &&
          s != 'settled';
    }).toList();
  }

  List<PaymentOrderModel> get _pendingConfirmOrders {
    final uid = _user?.id;
    return _orders.where((o) {
      if (!o.isPendingConfirmation) return false;
      if (_user?.role == UserRole.admin) return true;
      return uid != null && o.payeeUserId == uid;
    }).toList();
  }

  Future<void> _payAuctionAward(AuctionAwardModel award) async {
    final outstanding = double.tryParse(award.outstandingAmount) ?? 0.0;
    if (outstanding <= 0) return;
    final isCollectorBuyer = _user?.role == UserRole.kabadiwala;
    final order = await showPaymentSettlementDialog(
      context,
      settlementType: 'auction_award',
      auctionAwardId: award.id,
      payerLabel: isCollectorBuyer
          ? 'Collector (Payer)'
          : '${award.facilityName ?? award.recyclerName ?? "Recycler"} (Payer)',
      payeeLabel: isCollectorBuyer
          ? '${award.sellerName ?? "Household"} (Payee)'
          : '${award.sellerName ?? "Collector"} (Payee)',
      maxAmountInr: outstanding,
      allowPartialAmount: true,
      paymentService: _paymentService,
    );
    if (order != null && mounted) {
      _showSnack('Payment order ${order.orderReference} recorded.');
      await _loadAll();
    }
  }

  Future<void> _payPickup(PickupRequestModel pickup) async {
    final tx = pickup.transaction;
    if (tx == null) return;
    final order = await showPaymentSettlementDialog(
      context,
      settlementType: 'pickup_transaction',
      transactionId: tx.id,
      payerLabel: '${_user?.name ?? "Collector"} (Payer)',
      payeeLabel: 'Household Seller (Payee)',
      maxAmountInr: tx.totalAmountInr,
      allowPartialAmount: false,
      paymentService: _paymentService,
    );
    if (order != null && mounted) {
      _showSnack('Pickup payment ${order.orderReference} recorded.');
      await _loadAll();
    }
  }

  Future<void> _confirmManualOrder(PaymentOrderModel order) async {
    final confirmed = await showManualPaymentConfirmDialog(
      context,
      order: order,
      paymentService: _paymentService,
    );
    if (confirmed != null && mounted) {
      _showSnack('Confirmed receipt for ${confirmed.orderReference}.');
      await _loadAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = _user?.role;
    final title = switch (role) {
      UserRole.kabadiwala => 'Collector Payments & Settlements',
      UserRole.recycler => 'Recycler Payments & Settlements',
      _ => 'Payments & Digital Receipts',
    };

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Refresh Payments',
              onPressed: _loading ? null : _loadAll,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(
                text:
                    'Action Due (${_payableAwards.length + _payablePickups.length + _pendingConfirmOrders.length})',
              ),
              Tab(text: 'Payment Orders (${_orders.length})'),
              Tab(text: 'Digital Receipts (${_receipts.length})'),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (_loading) const LinearProgressIndicator(minHeight: 3),
              Expanded(
                child: !AuthService.instance.isAuthenticated
                    ? const Center(
                        child: Text('Sign in to manage direct payments and receipts.'),
                      )
                    : _error != null && _orders.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: AppColors.error),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    style: AdaptiveButtonStyles.inlinePrimary,
                                    onPressed: _loadAll,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : TabBarView(
                            controller: _tabController,
                            children: [
                              _buildActionDueTab(),
                              _buildOrdersTab(),
                              _buildReceiptsTab(),
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCapabilitiesBanner() {
    final caps = _caps;
    if (caps == null) return const SizedBox.shrink();
    return AppCard(
      backgroundColor: AppColors.primary.withValues(alpha: 0.05),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            caps.livePayoutsEnabled
                ? Icons.verified_outlined
                : Icons.security_rounded,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  caps.livePayoutsEnabled
                      ? 'Direct Payer-to-Payee Settlement Active'
                      : 'Direct Settlement Active (${caps.providerMode.toUpperCase()} Gateway Mode)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: AppTypography.of(context).body,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Supported directions: Collector → Household and Recycler → Collector. Cash and direct UPI require counterparty confirmation.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionDueTab() {
    final uid = _user?.id;
    final incomingSellerAwards = (_awards?.sellerAwards ?? const <AuctionAwardModel>[])
        .where((a) => a.paymentStatus != 'paid')
        .toList();

    return RefreshIndicator(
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCapabilitiesBanner(),
                const SizedBox(height: 16),
                if (_pendingConfirmOrders.isNotEmpty) ...[
                  Text(
                    'Awaiting Your Counterparty Confirmation (${_pendingConfirmOrders.length})',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ..._pendingConfirmOrders.map((o) => _buildOrderCard(o, uid)),
                  const SizedBox(height: 16),
                ],
                if (_payableAwards.isNotEmpty) ...[
                  Text(
                    'Awarded Auctions Payable (${_payableAwards.length})',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ..._payableAwards.map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        padding: const EdgeInsets.all(14),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Award ${a.auctionId.substring(0, a.auctionId.length >= 8 ? 8 : a.auctionId.length)} • ${a.awardedQuantity} ${a.unit}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Payee: ${a.sellerName ?? a.sellerUserId} • Due INR ${a.outstandingAmount} of INR ${a.agreedAmountTotal}',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: AppTypography.of(context).secondary,
                                  ),
                                ),
                              ],
                            ),
                            ElevatedButton.icon(
                              style: AdaptiveButtonStyles.inlinePrimary,
                              onPressed: () => _payAuctionAward(a),
                              icon: const Icon(Icons.payments_outlined, size: 17),
                              label: const Text('Initiate Payment'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_payablePickups.isNotEmpty) ...[
                  Text(
                    'Household Pickups Pending Settlement (${_payablePickups.length})',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ..._payablePickups.map(
                    (p) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        padding: const EdgeInsets.all(14),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${p.listingTitle ?? "Pickup"} • ${(p.listingCategory ?? "scrap").toUpperCase()}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Amount: INR ${p.transaction!.totalAmountInr.toStringAsFixed(2)} • Status: ${p.transaction!.paymentStatus}',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: AppTypography.of(context).secondary,
                                  ),
                                ),
                              ],
                            ),
                            ElevatedButton.icon(
                              style: AdaptiveButtonStyles.inlinePrimary,
                              onPressed: () => _payPickup(p),
                              icon: const Icon(Icons.payments_outlined, size: 17),
                              label: const Text('Pay Household'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (incomingSellerAwards.isNotEmpty) ...[
                  Text(
                    'Receivable Auction Settlements (${incomingSellerAwards.length})',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ...incomingSellerAwards.map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Buyer: ${a.facilityName ?? a.recyclerName ?? a.recyclerUserId}',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Due INR ${a.outstandingAmount} of INR ${a.agreedAmountTotal} • ${a.paymentStatus.toUpperCase()}',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: AppTypography.of(context).secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              style: AdaptiveButtonStyles.inlineOutlined,
                              onPressed: () async {
                                try {
                                  final r = await _paymentService
                                      .issueAuctionPaymentReceipt(a.id);
                                  if (!mounted) return;
                                  await showDigitalReceiptDialog(
                                    context,
                                    r,
                                    paymentService: _paymentService,
                                  );
                                } on PaymentApiException catch (e) {
                                  _showSnack(e.message, error: true);
                                }
                              },
                              icon: const Icon(Icons.receipt_long_outlined, size: 16),
                              label: const Text('Receipt'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (_pendingConfirmOrders.isEmpty &&
                    _payableAwards.isEmpty &&
                    _payablePickups.isEmpty &&
                    incomingSellerAwards.isEmpty)
                  const AppCard(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'No pending payments or counterparty confirmations right now.',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersTab() {
    final uid = _user?.id;
    return RefreshIndicator(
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
            child: _orders.isEmpty
                ? const AppCard(
                    padding: EdgeInsets.all(20),
                    child: Text('No payment orders recorded yet.'),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final o in _orders) _buildOrderCard(o, uid),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderCard(PaymentOrderModel o, String? currentUserId) {
    final canConfirm =
        o.isPendingConfirmation &&
        (_user?.role == UserRole.admin ||
            (currentUserId != null && o.payeeUserId == currentUserId));

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${o.orderReference} • ${o.currency} ${o.amountInr.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: AppTypography.of(context).cardHeading,
                    ),
                  ),
                ),
                PaymentStatusBadge(
                  status: o.paymentStatus,
                  signatureStatus: o.signatureVerificationStatus,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${o.payerLabel} → ${o.payeeLabel}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              'Method: ${o.paymentMethod.replaceAll('_', ' ').toUpperCase()} (${o.providerMode.toUpperCase()})'
              '${o.externalTransactionReference != null ? ' • Ref: ${o.externalTransactionReference}' : ''}',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppTypography.of(context).secondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canConfirm)
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () => _confirmManualOrder(o),
                    icon: const Icon(Icons.verified_outlined, size: 17),
                    label: const Text('Confirm Receipt'),
                  ),
                if (o.transactionId != null)
                  OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () async {
                      try {
                        final r = await _paymentService
                            .issueTransactionPaymentReceipt(o.transactionId!);
                        if (!mounted) return;
                        await showDigitalReceiptDialog(
                          context,
                          r,
                          paymentService: _paymentService,
                        );
                      } on PaymentApiException catch (e) {
                        _showSnack(e.message, error: true);
                      }
                    },
                    icon: const Icon(Icons.receipt_long_outlined, size: 16),
                    label: const Text('Pickup Receipt'),
                  ),
                if (o.auctionAwardId != null)
                  OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () async {
                      try {
                        final r = await _paymentService
                            .issueAuctionPaymentReceipt(o.auctionAwardId!);
                        if (!mounted) return;
                        await showDigitalReceiptDialog(
                          context,
                          r,
                          paymentService: _paymentService,
                        );
                      } on PaymentApiException catch (e) {
                        _showSnack(e.message, error: true);
                      }
                    },
                    icon: const Icon(Icons.receipt_long_outlined, size: 16),
                    label: const Text('Auction Receipt'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptsTab() {
    return RefreshIndicator(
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DigitalReceiptsScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.search_rounded, size: 17),
                    label: const Text('Search All Receipts'),
                  ),
                ),
                const SizedBox(height: 10),
                if (_receipts.isEmpty)
                  const AppCard(
                    padding: EdgeInsets.all(20),
                    child: Text('No digital receipts issued yet.'),
                  )
                else
                  ..._receipts.map(
                    (r) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        onTap: () => showDigitalReceiptDialog(
                          context,
                          r,
                          paymentService: _paymentService,
                        ),
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${r.typeLabel} • ${r.receiptCode}',
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    r.materialDescription,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (r.amountInr != null)
                              Text(
                                '${r.currency} ${r.amountInr!.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                          ],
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
