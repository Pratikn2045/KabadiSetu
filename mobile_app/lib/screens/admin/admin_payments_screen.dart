import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/payment_receipt_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/payment_service.dart';
import '../../widgets/app_card.dart';
import '../../widgets/payments/payment_status_badge.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../../widgets/responsive_layout.dart';

/// Admin-only operational payment monitoring, receipt search & refund verification screen.
class AdminPaymentsScreen extends StatefulWidget {
  final PaymentService? paymentService;

  const AdminPaymentsScreen({super.key, this.paymentService});

  @override
  State<AdminPaymentsScreen> createState() => _AdminPaymentsScreenState();
}

class _AdminPaymentsScreenState extends State<AdminPaymentsScreen> {
  PaymentService get _service => widget.paymentService ?? PaymentService.instance;

  final _searchCtrl = TextEditingController();
  String? _statusFilter;
  bool _loading = false;
  String? _error;
  AdminPaymentOverviewModel? _overview;
  GatewayCapabilitiesModel? _caps;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.currentUser?.role == UserRole.admin) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchAdminPaymentsOverview(
          statusFilter: _statusFilter,
          query: _searchCtrl.text.trim(),
        ),
        _service.fetchCapabilities().then<GatewayCapabilitiesModel?>((v) => v).catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _overview = results[0] as AdminPaymentOverviewModel;
        _caps = results[1] as GatewayCapabilitiesModel?;
        _loading = false;
      });
    } on PaymentApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _refundOrder(PaymentOrderModel order) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<String>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Mark Payment Refunded',
        maxWidth: 440,
        disposeOnUnmount: [reasonCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Order: ${order.orderReference} • INR ${order.amountInr.toStringAsFixed(2)}'),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Refund / Dispute Reason',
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
            onPressed: () => Navigator.of(ctx).pop(
              reasonCtrl.text.trim().isEmpty
                  ? 'Admin dispute refund'
                  : reasonCtrl.text.trim(),
            ),
            child: const Text('Mark Refunded'),
          ),
        ],
      ),
    );
    if (confirm == null || !mounted) return;
    try {
      await _service.adminRefundOrder(order.id, reason: confirm);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Order marked refunded & audit logged.')),
        );
      }
    } on PaymentApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    if (user == null || user.role != UserRole.admin) {
      return Theme(
        data: AppTheme.themeForContext(context),
        child: Scaffold(
          appBar: AppBar(title: const Text('Payments Monitor')),
          body: const Center(
            child: Text('Admin role required for platform payment monitoring.'),
          ),
        ),
      );
    }

    final typo = AppTypography.of(context);
    final ov = _overview;
    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Platform Payments & Receipts'),
          actions: [
            IconButton(
              tooltip: 'Digital Receipts Archive',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DigitalReceiptsScreen(paymentService: _service),
                ),
              ),
              icon: const Icon(Icons.receipt_long_outlined),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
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
                    if (_caps != null)
                      AppCard(
                        padding: const EdgeInsets.all(14),
                        backgroundColor: AppColors.surfaceVariant,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Gateway Provider: ${_caps!.activeProvider} (${_caps!.providerMode.toUpperCase()}) • Wallet/Escrow: NONE',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            if (_caps!.blockingReason != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                _caps!.blockingReason!,
                                style: TextStyle(
                                  fontSize: typo.secondary,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (ov != null)
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _StatBox('Total', '${ov.totalOrders}'),
                          _StatBox('Pending', '${ov.pendingCount}'),
                          _StatBox('Reported', '${ov.manuallyReportedCount}'),
                          _StatBox('Settled', '${ov.verifiedOrConfirmedCount}'),
                          _StatBox('Failed', '${ov.failedCount}'),
                          _StatBox('Disputed', '${ov.disputedCount}'),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Search KS-PAY ref or UTR / gateway payment ID...',
                              prefixIcon: Icon(Icons.search_rounded),
                            ),
                            onSubmitted: (_) => _load(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: AdaptiveButtonStyles.inlinePrimary,
                          onPressed: _loading ? null : _load,
                          child: const Text('Search'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in <(String?, String)>[
                          (null, 'All'),
                          ('manually_reported', 'Awaiting Confirm'),
                          ('initiated', 'Pending Gateway'),
                          ('failed', 'Failed'),
                          ('verified', 'Verified'),
                          ('counterparty_confirmed', 'Confirmed'),
                          ('disputed', 'Disputed'),
                        ])
                          FilterChip(
                            selected: _statusFilter == entry.$1,
                            label: Text(entry.$2),
                            onSelected: (_) {
                              setState(() => _statusFilter = entry.$1);
                              _load();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_loading && ov == null)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      AppCard(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      )
                    else if (ov == null || ov.orders.isEmpty)
                      const AppCard(
                        padding: EdgeInsets.all(20),
                        child: Text('No direct payment orders match this filter.'),
                      )
                    else
                      ...ov.orders.map(
                        (o) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      o.orderReference,
                                      style: const TextStyle(fontWeight: FontWeight.w800),
                                    ),
                                    PaymentStatusBadge(
                                      status: o.paymentStatus,
                                      signatureStatus: o.signatureVerificationStatus,
                                    ),
                                    Text(
                                      'INR ${o.amountInr.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primaryDark,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text('${o.payerLabel} → ${o.payeeLabel} • ${o.paymentMethod}'),
                                if (o.externalTransactionReference != null)
                                  Text(
                                    'Ref: ${o.externalTransactionReference}',
                                    style: TextStyle(
                                      fontSize: typo.secondary,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                if (o.failureReason != null)
                                  Text(
                                    'Reason: ${o.failureReason}',
                                    style: TextStyle(
                                      fontSize: typo.secondary,
                                      color: AppColors.error,
                                    ),
                                  ),
                                if (o.isFinalized) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    style: AdaptiveButtonStyles.inlineOutlined,
                                    onPressed: () => _refundOrder(o),
                                    icon: const Icon(Icons.replay_rounded, size: 16),
                                    label: const Text('Mark Refunded'),
                                  ),
                                ],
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
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;

  const _StatBox(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: AppColors.primaryDark,
            ),
          ),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
