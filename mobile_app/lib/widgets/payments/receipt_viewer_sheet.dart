import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/payment_receipt_models.dart';
import '../../screens/disputes/dispute_centre_screen.dart';
import '../../services/payment_service.dart';
import '../app_card.dart';
import '../responsive_layout.dart';

Future<void> showDigitalReceiptDialog(
  BuildContext context,
  DigitalReceiptModel receipt, {
  PaymentService? paymentService,
}) {
  final svc = paymentService ?? PaymentService.instance;
  return showDialog<void>(
    context: context,
    builder: (ctx) => ResponsiveDialog(
      title: receipt.typeLabel,
      maxWidth: 560,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (receipt.estimateOnly)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warningContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.warning),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      receipt.disclaimer ??
                          'ESTIMATE ONLY — NOT FINAL SETTLEMENT',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  receipt.receiptCode,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: receipt.integrityValid
                      ? AppColors.successContainer
                      : AppColors.errorContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  receipt.integrityValid
                      ? 'HMAC VERIFIED'
                      : 'SIGNATURE MISMATCH',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: receipt.integrityValid
                        ? AppColors.primaryDark
                        : AppColors.error,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          _ReceiptFieldRow('Material', receipt.materialDescription),
          if (receipt.issuerName != null)
            _ReceiptFieldRow('Issuer / Payer', receipt.issuerName!),
          if (receipt.counterpartyName != null)
            _ReceiptFieldRow('Counterparty / Payee', receipt.counterpartyName!),
          if (receipt.weightKg != null)
            _ReceiptFieldRow(
              'Weight',
              '${receipt.weightKg!.toStringAsFixed(3)} kg',
            ),
          if (receipt.agreedRateInr != null)
            _ReceiptFieldRow(
              'Rate',
              'INR ${receipt.agreedRateInr!.toStringAsFixed(2)} / kg',
            ),
          if (receipt.amountInr != null)
            _ReceiptFieldRow(
              'Amount',
              '${receipt.currency} ${receipt.amountInr!.toStringAsFixed(2)}',
            ),
          if (receipt.paymentMode != null)
            _ReceiptFieldRow(
              'Payment Mode',
              receipt.paymentMode!.replaceAll('_', ' ').toUpperCase(),
            ),
          if (receipt.gatewayPaymentReference != null)
            _ReceiptFieldRow('Payment Ref / UTR', receipt.gatewayPaymentReference!),
          _ReceiptFieldRow(
            'Issued At',
            receipt.issuedAt.toLocal().toString().split('.').first,
          ),
          const SizedBox(height: 10),
          Text(
            'Integrity Hash: ${receipt.integrityHash}',
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
      actions: [
        OutlinedButton.icon(
          style: AdaptiveButtonStyles.inlineOutlined,
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(text: receipt.formattedSummaryText()),
            );
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Receipt summary copied to clipboard.')),
              );
            }
          },
          icon: const Icon(Icons.share_outlined, size: 17),
          label: const Text('Copy Summary'),
        ),
        OutlinedButton.icon(
          style: AdaptiveButtonStyles.inlineOutlined,
          onPressed: () async {
            String htmlOut;
            try {
              htmlOut = await svc.fetchReceiptHtml(receipt.receiptCode);
            } catch (_) {
              htmlOut = receipt.formattedSummaryText();
            }
            await Clipboard.setData(ClipboardData(text: htmlOut));
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Printable receipt HTML copied.')),
              );
            }
          },
          icon: const Icon(Icons.print_outlined, size: 17),
          label: const Text('Copy Printable HTML'),
        ),
        OutlinedButton.icon(
          style: AdaptiveButtonStyles.inlineOutlined,
          onPressed: () async {
            if (!ctx.mounted) return;
            await showCreateDisputeDialog(
              ctx,
              subjectType: receipt.transactionId != null
                  ? 'transaction'
                  : (receipt.auctionAwardId != null
                        ? 'auction_award'
                        : (receipt.pickupId != null ? 'pickup' : 'account_platform')),
              subjectId: receipt.transactionId ??
                  receipt.auctionAwardId ??
                  receipt.pickupId,
              prefillTitle: 'Issue with ${receipt.receiptCode}',
            );
          },
          icon: const Icon(Icons.report_problem_outlined, size: 17),
          label: const Text('Report Issue'),
        ),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class _ReceiptFieldRow extends StatelessWidget {
  final String label;
  final String value;

  const _ReceiptFieldRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Authorized searchable Digital Receipts archive & verification center.
class DigitalReceiptsScreen extends StatefulWidget {
  final PaymentService? paymentService;
  final String? initialType;

  const DigitalReceiptsScreen({
    super.key,
    this.paymentService,
    this.initialType,
  });

  @override
  State<DigitalReceiptsScreen> createState() => _DigitalReceiptsScreenState();
}

class _DigitalReceiptsScreenState extends State<DigitalReceiptsScreen> {
  PaymentService get _service => widget.paymentService ?? PaymentService.instance;

  final _searchCtrl = TextEditingController();
  String? _selectedType;
  bool _loading = false;
  String? _error;
  List<DigitalReceiptModel> _receipts = const [];

  @override
  void initState() {
    super.initState();
    _selectedType = widget.initialType;
    _load();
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
      final rows = await _service.listReceipts(
        receiptType: _selectedType,
        query: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _receipts = rows;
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

  @override
  Widget build(BuildContext context) {
    final typo = AppTypography.of(context);
    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Digital Receipts'),
          actions: [
            IconButton(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh Receipts',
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
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Search receipt code, material, or reference...',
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
                          ('pickup', 'Pickup'),
                          ('weighment', 'Weighment'),
                          ('valuation_estimate', 'Estimates'),
                          ('payment', 'Payments'),
                        ])
                          FilterChip(
                            selected: _selectedType == entry.$1,
                            label: Text(entry.$2),
                            onSelected: (_) {
                              setState(() => _selectedType = entry.$1);
                              _load();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_loading)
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
                    else if (_receipts.isEmpty)
                      const AppCard(
                        padding: EdgeInsets.all(20),
                        child: Text('No immutable digital receipts match this filter yet.'),
                      )
                    else
                      ..._receipts.map(
                        (r) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            onTap: () => showDigitalReceiptDialog(
                              context,
                              r,
                              paymentService: _service,
                            ),
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${r.typeLabel} • ${r.receiptCode}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: typo.cardHeading,
                                        ),
                                      ),
                                    ),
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
                                const SizedBox(height: 4),
                                Text(r.materialDescription),
                                if (r.estimateOnly)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 4),
                                    child: Text(
                                      'ESTIMATE ONLY — NOT FINAL SETTLEMENT',
                                      style: TextStyle(
                                        color: AppColors.warning,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () => showDigitalReceiptDialog(
                                      context,
                                      r,
                                      paymentService: _service,
                                    ),
                                    icon: const Icon(Icons.visibility_outlined, size: 16),
                                    label: const Text('View Receipt'),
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
        ),
      ),
    );
  }
}
