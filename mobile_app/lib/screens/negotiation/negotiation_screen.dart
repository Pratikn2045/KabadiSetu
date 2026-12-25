import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/negotiation_models.dart';
import '../../models/waste_detection_result.dart';
import '../../services/negotiation_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../collector_pooling/collector_pooling_screen.dart';
import '../listings/waste_listings_screen.dart';

/// Phase 6 Smart Negotiation & 3-Channel Net-Return Optimization screen.
///
/// Compares Sell Individually vs. Collective Pooling vs. Auction Marketplace and
/// individual buyer offers on a pure Decimal Net-Return basis without ever
/// auto-accepting offers, auto-awarding auctions, or fabricating rates.
class NegotiationScreen extends StatefulWidget {
  final String? initialCategory;
  final double? initialQuantityKg;
  final String? initialGrade;
  final String? initialQuality;
  final String? initialCity;
  final String initialSellerContext;
  final String? wasteListingId;
  final String? collectorInventoryItemId;
  final String? scrapPoolId;
  final String? auctionId;
  final double? initialTransportCost;
  final double? initialLaborCost;
  final double? initialHandlingCost;
  final double? initialManualRate;
  final NegotiationClient? client;

  const NegotiationScreen({
    super.key,
    this.initialCategory,
    this.initialQuantityKg,
    this.initialGrade,
    this.initialQuality,
    this.initialCity,
    this.initialSellerContext = 'household',
    this.wasteListingId,
    this.collectorInventoryItemId,
    this.scrapPoolId,
    this.auctionId,
    this.initialTransportCost,
    this.initialLaborCost,
    this.initialHandlingCost,
    this.initialManualRate,
    this.client,
  });

  @override
  State<NegotiationScreen> createState() => _NegotiationScreenState();
}

class _NegotiationScreenState extends State<NegotiationScreen> {
  late final NegotiationClient _client;

  late String _materialCategory;
  late String _quality;
  late String _unit;
  late String _sellerContext;

  late final TextEditingController _qtyController;
  late final TextEditingController _gradeController;
  late final TextEditingController _cityController;
  late final TextEditingController _transportController;
  late final TextEditingController _laborController;
  late final TextEditingController _handlingController;
  late final TextEditingController _platformController;
  late final TextEditingController _otherExpController;
  late final TextEditingController _contaminationPctController;
  late final TextEditingController _poolTransportController;
  late final TextEditingController _poolHandlingController;
  late final TextEditingController _poolOpsFeeController;
  late final TextEditingController _poolBonusController;
  late final TextEditingController _manualBenchmarkController;

  final List<BuyerQuoteInputModel> _customOffers = [];
  bool _showPoolCosts = false;
  bool _loading = false;
  String? _errorMessage;
  NegotiationRecommendResponseModel? _analysis;

  static const List<String> _qualities = [
    'clean',
    'graded',
    'mixed',
    'contaminated',
  ];

  static const Map<String, String> _qualityLabels = {
    'clean': 'Clean & Dry',
    'graded': 'Graded / Sorted',
    'mixed': 'Mixed / Unsorted',
    'contaminated': 'Contaminated / Wet',
  };

  static const Map<String, String> _contextLabels = {
    'household': 'Household Scrap',
    'collector_inventory': 'Collector Inventory',
    'collective_pool': 'Collective Pool',
    'auction': 'Auction Lot',
  };

  @override
  void initState() {
    super.initState();
    _client = widget.client ?? NegotiationService();
    _materialCategory = _normalizeCategory(widget.initialCategory ?? 'plastic');
    _quality = _qualities.contains(widget.initialQuality)
        ? widget.initialQuality!
        : 'clean';
    _unit = 'kg';
    _sellerContext = _contextLabels.containsKey(widget.initialSellerContext)
        ? widget.initialSellerContext
        : 'household';

    _qtyController = TextEditingController(
      text: widget.initialQuantityKg != null
          ? widget.initialQuantityKg!.toStringAsFixed(1)
          : '25.0',
    );
    _gradeController = TextEditingController(text: widget.initialGrade ?? '');
    _cityController = TextEditingController(text: widget.initialCity ?? '');
    _transportController = TextEditingController(
      text: (widget.initialTransportCost ?? 0) > 0
          ? widget.initialTransportCost!.toStringAsFixed(0)
          : '0',
    );
    _laborController = TextEditingController(
      text: (widget.initialLaborCost ?? 0) > 0
          ? widget.initialLaborCost!.toStringAsFixed(0)
          : '0',
    );
    _handlingController = TextEditingController(
      text: (widget.initialHandlingCost ?? 0) > 0
          ? widget.initialHandlingCost!.toStringAsFixed(0)
          : '0',
    );
    _platformController = TextEditingController(text: '0');
    _otherExpController = TextEditingController(text: '0');
    _contaminationPctController = TextEditingController(text: '0');
    _poolTransportController = TextEditingController(text: '0');
    _poolHandlingController = TextEditingController(text: '0');
    _poolOpsFeeController = TextEditingController(text: '0');
    _poolBonusController = TextEditingController(text: '0');
    _manualBenchmarkController = TextEditingController(
      text: widget.initialManualRate != null
          ? widget.initialManualRate!.toStringAsFixed(2)
          : '',
    );
    _showPoolCosts = _sellerContext == 'collective_pool';
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _gradeController.dispose();
    _cityController.dispose();
    _transportController.dispose();
    _laborController.dispose();
    _handlingController.dispose();
    _platformController.dispose();
    _otherExpController.dispose();
    _contaminationPctController.dispose();
    _poolTransportController.dispose();
    _poolHandlingController.dispose();
    _poolOpsFeeController.dispose();
    _poolBonusController.dispose();
    _manualBenchmarkController.dispose();
    super.dispose();
  }

  String _normalizeCategory(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final cat in WasteCategoryInfo.supportedCategories) {
      if (lower == cat.id || lower.contains(cat.id)) return cat.id;
    }
    if (lower.contains('e-waste') || lower.contains('electronic')) {
      return 'ewaste';
    }
    if (lower.contains('cardboard')) return 'paper';
    if (lower.contains('iron') || lower.contains('copper')) return 'metal';
    return 'plastic';
  }

  double _numOrZero(TextEditingController ctrl) {
    final v = double.tryParse(ctrl.text.trim());
    if (v == null || !v.isFinite || v < 0) return 0.0;
    return v;
  }

  double? _positiveOrNull(TextEditingController ctrl) {
    final t = ctrl.text.trim();
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    if (v == null || !v.isFinite || v <= 0) return null;
    return v;
  }

  Future<void> _runAnalysis() async {
    final qty = double.tryParse(_qtyController.text.trim());
    if (qty == null || !qty.isFinite || qty <= 0) {
      setState(() {
        _errorMessage = 'Please enter a valid positive quantity.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final request = NegotiationRecommendRequestModel(
        materialCategory: _materialCategory,
        quantity: qty,
        unit: _unit,
        grade: _gradeController.text.trim().isEmpty
            ? null
            : _gradeController.text.trim(),
        quality: _quality,
        city: _cityController.text.trim().isEmpty
            ? null
            : _cityController.text.trim(),
        sellerContext: _sellerContext,
        wasteListingId: widget.wasteListingId,
        collectorInventoryItemId: widget.collectorInventoryItemId,
        scrapPoolId: widget.scrapPoolId,
        auctionId: widget.auctionId,
        transportCost: _numOrZero(_transportController),
        laborCost: _numOrZero(_laborController),
        handlingSortingCost: _numOrZero(_handlingController),
        platformCharge: _numOrZero(_platformController),
        otherExpenses: _numOrZero(_otherExpController),
        contaminationDeductionPct:
            _numOrZero(_contaminationPctController).clamp(0.0, 90.0),
        poolTransportCost: _numOrZero(_poolTransportController),
        poolHandlingCost: _numOrZero(_poolHandlingController),
        poolOperationalFee: _numOrZero(_poolOpsFeeController),
        expectedPoolRateBonusPerKg: _numOrZero(_poolBonusController),
        manualBenchmarkRatePerKg:
            _positiveOrNull(_manualBenchmarkController),
        customOffers: List.of(_customOffers),
      );

      final result = await _client.recommend(request);
      if (!mounted) return;
      setState(() {
        _analysis = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _showAddBuyerQuoteDialog() async {
    final added = await showDialog<BuyerQuoteInputModel>(
      context: context,
      builder: (_) => const _AddBuyerQuoteDialog(),
    );

    if (added != null && mounted) {
      setState(() {
        _customOffers.add(added);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Smart Negotiation & Net Return'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: ResponsivePageContainer(
            desktopMaxWidth: 1320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeroHeader(),
                const SizedBox(height: 18),
                ResponsiveSplitView(
                  primaryFlex: 5,
                  secondaryFlex: 6,
                  splitMinWidth: 920,
                  gap: 20,
                  primary: _buildInputCard(),
                  secondary: _buildResultsColumn(),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildHeroHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.trending_up_rounded,
              color: AppColors.accent,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Smart Negotiation & Net-Return Optimizer',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).sectionHeading,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Compare Individual Sale, Collective Pooling, and Auction Marketplace options side-by-side after transport, sorting, and contamination deductions. Advisory only — every transaction choice stays with you.',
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

  Widget _buildInputCard() {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Lot & Cost Inputs',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          AdaptiveFormPair(
            gap: 10,
            splitMinWidth: 420,
            first: DropdownButtonFormField<String>(
              initialValue: _materialCategory,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Material',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: WasteCategoryInfo.supportedCategories
                  .map(
                    (c) => DropdownMenuItem(
                      value: c.id,
                      child: Text(
                        WasteDetectionResult.formatCategoryName(c.id),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _materialCategory = v);
              },
            ),
            second: DropdownButtonFormField<String>(
              initialValue: _quality,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Quality',
                prefixIcon: Icon(Icons.verified_outlined),
              ),
              items: _qualities
                  .map(
                    (q) => DropdownMenuItem(
                      value: q,
                      child: Text(
                        _qualityLabels[q] ?? q,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _quality = v);
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _qtyController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Quantity',
                    prefixIcon: Icon(Icons.scale_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: _unit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: const [
                    DropdownMenuItem(value: 'kg', child: Text('kg')),
                    DropdownMenuItem(value: 'ton', child: Text('ton (1000 kg)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _unit = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdaptiveFormPair(
            gap: 10,
            splitMinWidth: 420,
            first: TextField(
              controller: _gradeController,
              decoration: const InputDecoration(
                labelText: 'Grade (Optional)',
                hintText: 'e.g., Clear PET',
              ),
            ),
            second: TextField(
              controller: _cityController,
              decoration: const InputDecoration(
                labelText: 'City (Optional)',
                hintText: 'e.g., Pune',
              ),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _sellerContext,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Seller Context',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            items: _contextLabels.entries
                .map(
                  (e) => DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _sellerContext = v);
            },
          ),
          const SizedBox(height: 14),
          Text(
            'Individual Sale Expenses & Deductions',
            style: TextStyle(
              fontSize: AppTypography.of(context).body,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          AdaptiveFormPair(
            gap: 10,
            splitMinWidth: 420,
            first: TextField(
              controller: _transportController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Transport (INR)',
              ),
            ),
            second: TextField(
              controller: _laborController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Labor (INR)',
              ),
            ),
          ),
          const SizedBox(height: 10),
          AdaptiveFormPair(
            gap: 10,
            splitMinWidth: 420,
            first: TextField(
              controller: _handlingController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Sorting/Handling (INR)',
              ),
            ),
            second: TextField(
              controller: _contaminationPctController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Contamination (%)',
              ),
            ),
          ),
          const SizedBox(height: 10),
          AdaptiveFormPair(
            gap: 10,
            splitMinWidth: 420,
            first: TextField(
              controller: _platformController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Platform Fee (INR)',
              ),
            ),
            second: TextField(
              controller: _otherExpController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Other Expenses (INR)',
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _manualBenchmarkController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Manual Indicative Rate Fallback (INR/kg, Optional)',
              hintText: 'Only used if live DB market rate is unavailable',
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: () => setState(() => _showPoolCosts = !_showPoolCosts),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showPoolCosts ? Icons.expand_less : Icons.expand_more,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Collective Pooling Extra Costs & Bonus Rate',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showPoolCosts) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _poolTransportController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Pool Transport (INR)',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _poolHandlingController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Pool Handling (INR)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _poolOpsFeeController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Pool Ops Fee (INR)',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _poolBonusController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Bulk Bonus (INR/kg)',
                    ),
                  ),
                ),
              ],
            ),
          ],
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Buyer Quotes to Compare',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                ),
                onPressed: _showAddBuyerQuoteDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Quote'),
              ),
            ],
          ),
          if (_customOffers.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Add any local kabadiwala/recycler quotes here, or analyze linked pickup/auction offers automatically.',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                ),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            ..._customOffers.asMap().entries.map((entry) {
              final idx = entry.key;
              final offer = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${offer.buyerName} — INR ${offer.offeredRatePerKg.toStringAsFixed(2)}/kg'
                          '${offer.doorstepPickup ? ' (Doorstep)' : ''}',
                          style: TextStyle(
                            fontSize: AppTypography.of(context).secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          setState(() => _customOffers.removeAt(idx));
                        },
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              _errorMessage!,
              style: TextStyle(
                color: AppColors.error,
                fontSize: AppTypography.of(context).secondary,
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            text: _loading
                ? 'Analyzing Net Returns...'
                : 'Analyze Offers & Net Return',
            icon: Icons.analytics_outlined,
            isLoading: _loading,
            onPressed: _loading ? null : _runAnalysis,
          ),
        ],
      ),
    );
  }

  Widget _buildResultsColumn() {
    if (_loading) {
      return const AppCard(
        padding: EdgeInsets.all(28),
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Computing Decimal net returns and counteroffer range...'),
          ],
        ),
      );
    }

    final analysis = _analysis;
    if (analysis == null) {
      final t = AppTypography.of(context);
      return AppCard(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.insights_rounded, size: 34, color: AppColors.primary),
            const SizedBox(height: 10),
            Text(
              'Ready for Transparent Net-Return Comparison',
              style: TextStyle(
                fontSize: t.cardHeading,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Enter your material, weight, operational costs, and any buyer quotes on the left, then select "Analyze Offers & Net Return". KabadiSetu will calculate break-even selling price, counteroffer range, and whether selling individually, pooling, or using an auction yields the highest net return.',
              style: TextStyle(
                fontSize: t.secondary,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ],
        ),
      );
    }

    final neg = analysis.negotiation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildRecommendationSummaryCard(analysis, neg),
        const SizedBox(height: 16),
        _buildChannelComparisonSection(analysis.channelComparisons),
        const SizedBox(height: 16),
        _buildOfferComparisonSection(analysis.offerComparisons),
        const SizedBox(height: 16),
        AppCard(
          backgroundColor: AppColors.surfaceVariant,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.gavel_outlined,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  analysis.disclaimer,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRecommendationSummaryCard(
    NegotiationRecommendResponseModel analysis,
    NegotiationRangeModel neg,
  ) {
    return AppCard(
      borderSide: const BorderSide(color: AppColors.accent, width: 1.4),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.secondaryLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'ADVISORY ONLY — YOU DECIDE',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).statusChip,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              if (neg.benchmarkIsIndicative)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.warningContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'INDICATIVE MANUAL BENCHMARK',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).statusChip,
                      fontWeight: FontWeight.bold,
                      color: AppColors.warning,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            analysis.bestNetOptionLabel != null
                ? 'Best Net Option: ${analysis.bestNetOptionLabel}'
                : 'Negotiation Range & Break-Even Analysis',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          if (analysis.bestEstimatedNetReturn != null) ...[
            const SizedBox(height: 4),
            Text(
              'Best Estimated Net Return: INR ${analysis.bestEstimatedNetReturn!.toStringAsFixed(2)} (${analysis.quantityKg.toStringAsFixed(1)} kg)',
              style: TextStyle(
                fontSize: AppTypography.of(context).body,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _metricBox(
                'Break-Even Floor',
                'INR ${neg.breakEvenPerKg.toStringAsFixed(2)}/kg',
              ),
              if (neg.recommendedMinAcceptablePerKg != null)
                _metricBox(
                  'Min Acceptable',
                  'INR ${neg.recommendedMinAcceptablePerKg!.toStringAsFixed(2)}/kg',
                ),
              if (neg.recommendedTargetPerKg != null)
                _metricBox(
                  'Target Counteroffer',
                  'INR ${neg.recommendedTargetPerKg!.toStringAsFixed(2)}/kg',
                ),
              if (neg.recommendedStretchPerKg != null)
                _metricBox(
                  'Stretch Target',
                  'INR ${neg.recommendedStretchPerKg!.toStringAsFixed(2)}/kg',
                ),
              if (neg.acceptVsCounterImpactInr != null)
                _metricBox(
                  'Counteroffer Upside',
                  '+INR ${neg.acceptVsCounterImpactInr!.toStringAsFixed(2)}',
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              neg.acceptVsRejectSummary,
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
          if (neg.reasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'How This Was Calculated',
              style: TextStyle(
                fontSize: AppTypography.of(context).body,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            ...neg.reasons.map(
              (r) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    Expanded(
                      child: Text(
                        r,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          color: AppColors.textSecondary,
                          height: 1.35,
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

  Widget _metricBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: AppTypography.of(context).caption,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: AppTypography.of(context).body,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChannelComparisonSection(List<ChannelNetReturn> channels) {
    final isDesktop =
        MediaQuery.sizeOf(context).width > ScreenSize.tabletMax;

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '3-Channel Net-Return Comparison',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          if (isDesktop && channels.isNotEmpty)
            DesktopDataTableCard(
              minTableWidth: 680,
              columns: const [
                DataColumn(label: Text('Channel')),
                DataColumn(label: Text('Rate/kg')),
                DataColumn(label: Text('Gross')),
                DataColumn(label: Text('Deductions + Exp.')),
                DataColumn(label: Text('Net Return')),
                DataColumn(label: Text('Vs Best')),
              ],
              rows: channels.map((c) {
                return DataRow(
                  selected: c.isRecommended,
                  cells: [
                    DataCell(
                      Text(
                        c.isRecommended
                            ? '${c.channelLabel} (Recommended)'
                            : c.channelLabel,
                        style: TextStyle(
                          fontWeight: c.isRecommended
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        c.rateUsedPerKg != null
                            ? 'INR ${c.rateUsedPerKg!.toStringAsFixed(2)}'
                            : 'No Rate',
                      ),
                    ),
                    DataCell(Text('INR ${c.grossAmount.toStringAsFixed(2)}')),
                    DataCell(
                      Text(
                        'INR ${(c.qualityDeductions + c.totalExpenses).toStringAsFixed(2)}',
                      ),
                    ),
                    DataCell(
                      Text(
                        'INR ${c.estimatedNetReturn.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    DataCell(
                      Text(
                        c.isRecommended
                            ? 'Best'
                            : 'INR ${c.differenceVsBest.toStringAsFixed(2)}',
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          const SizedBox(height: 10),
          ...channels.map(
            (c) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.isRecommended
                      ? AppColors.secondaryLight.withValues(alpha: 0.45)
                      : AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.isRecommended
                        ? AppColors.primary
                        : AppColors.borderLight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.channelLabel,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (c.isRecommended)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'BEST NET RETURN',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: AppTypography.of(context).statusChip,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.rateUsedPerKg != null
                          ? 'Net: INR ${c.estimatedNetReturn.toStringAsFixed(2)} (INR ${c.netReturnPerKg.toStringAsFixed(2)}/kg) | Gross: INR ${c.grossAmount.toStringAsFixed(2)} | Deductions+Exp: INR ${(c.qualityDeductions + c.totalExpenses).toStringAsFixed(2)}'
                          : 'No rate benchmark available for this channel.',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.explanation,
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (c.channel == 'sell_individually')
                          OutlinedButton(
                            style: AdaptiveButtonStyles.inlineOutlined,
                            onPressed: () {
                              Navigator.of(context).push(
                                PageTransitions.slideFadeRoute(
                                  WasteListingsScreen(
                                    prefillTitle:
                                        '${WasteDetectionResult.formatCategoryName(_materialCategory)} Lot',
                                    prefillCategory: _materialCategory,
                                    prefillWeightKg: double.tryParse(
                                      _qtyController.text.trim(),
                                    ),
                                  ),
                                ),
                              );
                            },
                            child: const Text('Proceed to Listing'),
                          ),
                        if (c.channel == 'collective_pooling')
                          OutlinedButton(
                            style: AdaptiveButtonStyles.inlineOutlined,
                            onPressed: () {
                              Navigator.of(context).push(
                                PageTransitions.slideFadeRoute(
                                  const CollectorPoolingScreen(),
                                ),
                              );
                            },
                            child: const Text('View Collective Pools'),
                          ),
                        if (c.channel == 'auction_marketplace')
                          OutlinedButton(
                            style: AdaptiveButtonStyles.inlineOutlined,
                            onPressed: () {
                              Navigator.of(context).push(
                                PageTransitions.slideFadeRoute(
                                  const AuctionsScreen(),
                                ),
                              );
                            },
                            child: const Text('Open Scrap Auctions'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfferComparisonSection(List<OfferNetComparison> offers) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Buyer Offers & Recycler Benchmarks (${offers.length})',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          if (offers.isEmpty)
            Text(
              'No active market prices, verified recycler rates, or custom buyer offers were found for this query. Add custom buyer quotes or configure an admin market rate to compare offers.',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            )
          else
            ...offers.map(
              (o) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: o.isBestOption
                        ? AppColors.secondaryLight.withValues(alpha: 0.4)
                        : AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: o.isBestOption
                          ? AppColors.primary
                          : AppColors.borderLight,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${o.buyerName} (${o.offerSource})',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).body,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Offered: INR ${o.offeredRatePerKg.toStringAsFixed(2)}/kg | Gross: INR ${o.grossAmount.toStringAsFixed(2)} | Deductions: INR ${o.qualityDeduction.toStringAsFixed(2)} | Expenses: INR ${o.transportAndExpenses.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            if (o.notes != null && o.notes!.isNotEmpty)
                              Text(
                                o.notes!,
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).caption,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'INR ${o.estimatedNetReturn.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                              fontWeight: FontWeight.bold,
                              color: o.isBestOption
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'INR ${o.netReturnPerKg.toStringAsFixed(2)}/kg',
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
        ],
      ),
    );
  }
}

class _AddBuyerQuoteDialog extends StatefulWidget {
  const _AddBuyerQuoteDialog();

  @override
  State<_AddBuyerQuoteDialog> createState() => _AddBuyerQuoteDialogState();
}

class _AddBuyerQuoteDialogState extends State<_AddBuyerQuoteDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _rateCtrl = TextEditingController();
  final TextEditingController _deductionCtrl = TextEditingController(text: '0');
  final TextEditingController _notesCtrl = TextEditingController();
  bool _doorstep = false;
  String? _validationError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _rateCtrl.dispose();
    _deductionCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveDialog(
      title: 'Add Buyer / Kabadi Quote',
      maxWidth: 440,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_validationError != null) ...[
            Text(
              _validationError!,
              style: TextStyle(
                color: AppColors.error,
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Buyer / Mandi Name',
              hintText: 'e.g., Local Kabadi Shop',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _rateCtrl,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Offered Rate (INR / kg)',
              hintText: 'e.g., 26.0',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _deductionCtrl,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Buyer Weighing / Extra Deduction (INR)',
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: () => setState(() => _doorstep = !_doorstep),
            child: Row(
              children: [
                Checkbox(
                  value: _doorstep,
                  onChanged: (v) => setState(() => _doorstep = v ?? false),
                ),
                const Expanded(
                  child: Text('Doorstep Pickup (No transport cost)'),
                ),
              ],
            ),
          ),
          TextField(
            controller: _notesCtrl,
            decoration: const InputDecoration(
              labelText: 'Terms / Notes (Optional)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            final name = _nameCtrl.text.trim();
            final rate = double.tryParse(_rateCtrl.text.trim());
            final ded = double.tryParse(_deductionCtrl.text.trim()) ?? 0.0;
            if (name.length < 2) {
              setState(() {
                _validationError = 'Enter a buyer name (at least 2 characters).';
              });
              return;
            }
            if (rate == null || rate <= 0) {
              setState(() {
                _validationError = 'Enter a valid offered rate greater than 0.';
              });
              return;
            }
            Navigator.of(context).pop(
              BuyerQuoteInputModel(
                buyerName: name,
                offeredRatePerKg: rate,
                doorstepPickup: _doorstep,
                extraDeductionInr: ded < 0 ? 0.0 : ded,
                notes: _notesCtrl.text.trim().isEmpty
                    ? null
                    : _notesCtrl.text.trim(),
              ),
            );
          },
          child: const Text('Add Offer'),
        ),
      ],
    );
  }
}
