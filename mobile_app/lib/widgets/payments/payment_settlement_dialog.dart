import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/payment_receipt_models.dart';
import '../../services/payment_service.dart';
import '../responsive_layout.dart';
import 'payment_status_badge.dart';

/// Direct payer-to-payee payment initiation & sandbox/manual checkout modal.
Future<PaymentOrderModel?> showPaymentSettlementDialog(
  BuildContext context, {
  required String settlementType, // pickup_transaction | auction_award
  String? transactionId,
  String? auctionAwardId,
  required String payerLabel,
  required String payeeLabel,
  required double maxAmountInr,
  bool allowPartialAmount = false,
  PaymentService? paymentService,
}) {
  return showDialog<PaymentOrderModel>(
    context: context,
    builder: (ctx) => _PaymentSettlementDialog(
      settlementType: settlementType,
      transactionId: transactionId,
      auctionAwardId: auctionAwardId,
      payerLabel: payerLabel,
      payeeLabel: payeeLabel,
      maxAmountInr: maxAmountInr,
      allowPartialAmount: allowPartialAmount,
      paymentService: paymentService ?? PaymentService.instance,
    ),
  );
}

Future<PaymentOrderModel?> showManualPaymentConfirmDialog(
  BuildContext context, {
  required PaymentOrderModel order,
  PaymentService? paymentService,
}) {
  final svc = paymentService ?? PaymentService.instance;
  final refCtrl = TextEditingController(
    text: order.externalTransactionReference ?? order.payerClaimedReference ?? '',
  );
  final notesCtrl = TextEditingController();
  bool busy = false;
  String? err;

  return showDialog<PaymentOrderModel>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => ResponsiveDialog(
        title: 'Confirm Direct Payment Receipt',
        maxWidth: 480,
        disposeOnUnmount: [refCtrl, notesCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Order: ${order.orderReference}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text('Payer: ${order.payerLabel} → Payee: ${order.payeeLabel}'),
                  Text(
                    'Reported Amount: INR ${order.amountInr.toStringAsFixed(2)} via ${order.paymentMethod.replaceAll('_', ' ').toUpperCase()}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: refCtrl,
              decoration: const InputDecoration(
                labelText: 'UTR / Cash Receipt Note (optional)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Confirmation Note (optional)',
              ),
            ),
            if (err != null) ...[
              const SizedBox(height: 10),
              Text(err!, style: const TextStyle(color: AppColors.error)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: busy
                ? null
                : () async {
                    setState(() {
                      busy = true;
                      err = null;
                    });
                    try {
                      final confirmed = await svc.confirmManualPayment(
                        orderId: order.id,
                        externalReference: refCtrl.text.trim(),
                        notes: notesCtrl.text.trim(),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop(confirmed);
                    } on PaymentApiException catch (e) {
                      setState(() {
                        busy = false;
                        err = e.message;
                      });
                    }
                  },
            child: Text(busy ? 'Confirming...' : 'Confirm Funds Received'),
          ),
        ],
      ),
    ),
  );
}

class _PaymentSettlementDialog extends StatefulWidget {
  final String settlementType;
  final String? transactionId;
  final String? auctionAwardId;
  final String payerLabel;
  final String payeeLabel;
  final double maxAmountInr;
  final bool allowPartialAmount;
  final PaymentService paymentService;

  const _PaymentSettlementDialog({
    required this.settlementType,
    this.transactionId,
    this.auctionAwardId,
    required this.payerLabel,
    required this.payeeLabel,
    required this.maxAmountInr,
    required this.allowPartialAmount,
    required this.paymentService,
  });

  @override
  State<_PaymentSettlementDialog> createState() =>
      _PaymentSettlementDialogState();
}

class _PaymentSettlementDialogState extends State<_PaymentSettlementDialog> {
  late final TextEditingController _amountCtrl;
  final _utrCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _method = 'digital_gateway';
  bool _loadingCaps = true;
  bool _busy = false;
  String? _error;
  GatewayCapabilitiesModel? _caps;
  PaymentOrderModel? _activeOrder;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.maxAmountInr.toStringAsFixed(2),
    );
    _loadCapabilities();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _utrCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCapabilities() async {
    try {
      final caps = await widget.paymentService.fetchCapabilities();
      if (!mounted) return;
      setState(() {
        _caps = caps;
        _loadingCaps = false;
      });
    } on PaymentApiException {
      if (!mounted) return;
      setState(() => _loadingCaps = false);
    }
  }

  Future<void> _submitInitiation() async {
    final parsedAmt = double.tryParse(_amountCtrl.text.trim());
    if (parsedAmt == null || parsedAmt <= 0 || parsedAmt > widget.maxAmountInr + 0.001) {
      setState(() {
        _error =
            'Enter a valid INR amount up to INR ${widget.maxAmountInr.toStringAsFixed(2)}.';
      });
      return;
    }
    if (_method == 'direct_upi' && _utrCtrl.text.trim().length < 6) {
      setState(() {
        _error = 'Enter a valid UTR / transaction reference (at least 6 characters).';
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final order = await widget.paymentService.initiateOrder(
        settlementType: widget.settlementType,
        transactionId: widget.transactionId,
        auctionAwardId: widget.auctionAwardId,
        paymentMethod: _method,
        amountInr: widget.allowPartialAmount ? parsedAmt : null,
        externalReference: _method == 'direct_upi' ? _utrCtrl.text.trim() : null,
        notes: _notesCtrl.text.trim(),
      );
      if (!mounted) return;
      if (_method != 'digital_gateway') {
        Navigator.of(context).pop(order);
        return;
      }
      setState(() {
        _activeOrder = order;
        _busy = false;
      });
    } on PaymentApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _runSandboxStep(String outcome) async {
    final order = _activeOrder;
    if (order == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await widget.paymentService.runSandboxCheckout(
        orderId: order.id,
        outcome: outcome,
      );
      if (!mounted) return;
      if (updated.isFinalized) {
        Navigator.of(context).pop(updated);
        return;
      }
      setState(() {
        _activeOrder = updated;
        _busy = false;
        if (updated.isFailed) {
          _error = updated.failureReason ?? 'Payment attempt failed.';
        }
      });
    } on PaymentApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final typo = AppTypography.of(context);
    final active = _activeOrder;

    return ResponsiveDialog(
      title: active == null ? 'Direct Settlement Payment' : 'Gateway Checkout (${active.providerMode.toUpperCase()})',
      maxWidth: 520,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Direct Settlement (No Platform Wallet / Escrow)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: typo.secondary,
                    color: AppColors.primaryDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text('Payer: ${widget.payerLabel}'),
                Text('Payee: ${widget.payeeLabel}'),
                Text(
                  'Payable Balance: INR ${widget.maxAmountInr.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (active == null) ...[
            if (_loadingCaps)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              )
            else if (_caps != null && !_caps!.livePayoutsEnabled)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warningContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _caps!.blockingReason ??
                      'Gateway running in sandbox mode; live Route onboarding required for real bank transfers.',
                  style: TextStyle(
                    fontSize: typo.statusChip,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            TextField(
              controller: _amountCtrl,
              enabled: widget.allowPartialAmount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: widget.allowPartialAmount
                    ? 'Payment Amount (INR, partial or full)'
                    : 'Agreed Amount (INR)',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _method,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Payment Method'),
              items: const [
                DropdownMenuItem(
                  value: 'digital_gateway',
                  child: Text('Digital Gateway (Server-Verified Checkout)'),
                ),
                DropdownMenuItem(
                  value: 'direct_upi',
                  child: Text('Direct UPI / Bank Transfer (UTR Claim + Confirm)'),
                ),
                DropdownMenuItem(
                  value: 'cash',
                  child: Text('Direct Cash (Counterparty Confirmation Required)'),
                ),
              ],
              onChanged: _busy
                  ? null
                  : (v) {
                      if (v == null) return;
                      setState(() {
                        _method = v;
                        _error = null;
                      });
                    },
            ),
            if (_method == 'direct_upi') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _utrCtrl,
                decoration: const InputDecoration(
                  labelText: 'UTR / Bank Reference (not gateway-verified)',
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Settlement Note (optional)',
              ),
            ),
          ] else ...[
            Row(
              children: [
                Text(
                  active.orderReference,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                PaymentStatusBadge(
                  status: active.paymentStatus,
                  signatureStatus: active.signatureVerificationStatus,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (active.providerOrderId != null)
              Text('Gateway Order ID: ${active.providerOrderId}'),
            Text('Amount: INR ${active.amountInr.toStringAsFixed(2)}'),
            const SizedBox(height: 10),
            if (active.isSandbox)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: _busy ? null : () => _runSandboxStep('paid'),
                    icon: const Icon(Icons.verified_rounded, size: 17),
                    label: Text(
                      active.isFailed
                          ? 'Retry Sandbox Payment'
                          : 'Complete Sandbox Checkout',
                    ),
                  ),
                  OutlinedButton(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: _busy ? null : () => _runSandboxStep('pending'),
                    child: const Text('Simulate Pending'),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    onPressed: _busy ? null : () => _runSandboxStep('failed'),
                    child: const Text('Simulate Failure'),
                  ),
                ],
              ),
            if (active.isFailed)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _activeOrder = null;
                            _error = null;
                          }),
                  child: const Text('Start Fresh Retry Order'),
                ),
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: AppColors.error)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(active),
          child: const Text('Close'),
        ),
        if (active == null)
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: _busy ? null : _submitInitiation,
            child: Text(
              _busy
                  ? 'Processing...'
                  : _method == 'digital_gateway'
                  ? 'Create Gateway Order'
                  : 'Submit Settlement Claim',
            ),
          ),
      ],
    );
  }
}
