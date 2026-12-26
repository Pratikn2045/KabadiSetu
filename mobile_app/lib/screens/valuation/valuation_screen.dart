import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/valuation_models.dart';
import '../../providers/valuation_controller.dart';
import '../../services/auth_service.dart';
import '../../services/payment_service.dart';
import '../../services/valuation_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import 'widgets/valuation_result_card.dart';

/// Scrap Valuation Calculator Screen (Phase 2D + Phase 6 Decimal Net Return).
///
/// Uses backend-supported categories and pricing endpoints via [ValuationController]
/// without hardcoding fabricated market rates.
class ValuationScreen extends StatefulWidget {
  final String? initialCategory;
  final String? initialMaterial;
  final double? initialQuantityKg;
  final String? scanId;
  final ValuationController? controller;
  final ValuationClient? valuationClient;
  final PaymentService? paymentService;

  const ValuationScreen({
    super.key,
    this.initialCategory,
    this.initialMaterial,
    this.initialQuantityKg,
    this.scanId,
    this.controller,
    this.valuationClient,
    this.paymentService,
  });

  @override
  State<ValuationScreen> createState() => _ValuationScreenState();
}

class _ValuationScreenState extends State<ValuationScreen> {
  late final ValuationController _controller;
  late final bool _ownsController;
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _manualRateController = TextEditingController();
  final TextEditingController _transportController = TextEditingController();
  final TextEditingController _laborController = TextEditingController();
  final TextEditingController _handlingController = TextEditingController();
  final TextEditingController _contaminationController =
      TextEditingController();
  final TextEditingController _gradeController = TextEditingController();
  bool _showAdvancedInputs = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = ValuationController(client: widget.valuationClient);
      _ownsController = true;
    }
    if (widget.initialQuantityKg != null && widget.initialQuantityKg! > 0) {
      final qtyStr = widget.initialQuantityKg!.toStringAsFixed(2);
      _quantityController.text = qtyStr;
      _controller.updateQuantity(qtyStr);
    }
    _controller.loadCatalog(
      initialCategory: widget.initialCategory,
      initialMaterial: widget.initialMaterial,
    );
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _manualRateController.dispose();
    _transportController.dispose();
    _laborController.dispose();
    _handlingController.dispose();
    _contaminationController.dispose();
    _gradeController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _handleClear() {
    _quantityController.clear();
    _manualRateController.clear();
    _transportController.clear();
    _laborController.clear();
    _handlingController.clear();
    _contaminationController.clear();
    _gradeController.clear();
    _controller.clearAll();
  }

  void _handleCalculateAnother() {
    _quantityController.clear();
    _controller.calculateAnother();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return Theme(
          data: AppTheme.themeForContext(context),
          child: Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Scrap Valuation')),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 20.0),
              child: ResponsivePageContainer(
                desktopMaxWidth: 1240,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeaderBanner(),
                    const SizedBox(height: 18),
                    if (widget.initialMaterial != null ||
                        widget.initialCategory != null) ...[
                      _buildScannedContextChip(),
                      const SizedBox(height: 16),
                    ],
                    if (_controller.isLoadingCatalog)
                      _buildCatalogLoadingCard()
                    else
                      ResponsiveSplitView(
                        primaryFlex: 5,
                        secondaryFlex: 5,
                        splitMinWidth: 880,
                        gap: 20,
                        primary: _buildCalculatorFormCard(),
                        secondary: _buildOutcomeSection(),
                      ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _buildHeaderBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.2),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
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
              Icons.calculate_rounded,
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
                  'Estimate Scrap Value',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Select a material and weight in kilograms to calculate value using backend rates.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: Colors.white,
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

  Widget _buildScannedContextChip() {
    return AppCard(
      backgroundColor: AppColors.secondaryLight,
      borderSide: const BorderSide(color: AppColors.accent),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Pre-selected from scan: ${widget.initialMaterial ?? widget.initialCategory}',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogLoadingCard() {
    return Semantics(
      liveRegion: true,
      label: 'Loading waste categories and backend pricing rates',
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
        child: Column(
          children: [
            const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
            const SizedBox(height: 16),
            Text(
              'Loading material categories...',
              style: TextStyle(
                fontSize: AppTypography.of(context).body,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalculatorFormCard() {
    final materials = _controller.materials;
    final selected = _controller.selectedMaterial;

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_controller.hasPricingConfigured) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 17,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Showing backend-supported waste categories. Live per-kg market rates will apply once backend pricing is active.',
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
            const SizedBox(height: 14),
          ],

          // 1. Material Category Dropdown
          Text(
            'Material Category',
            style: TextStyle(
              fontSize: AppTypography.of(context).formLabel,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<ValuationMaterialOption>(
            key: ValueKey('material_${selected?.id}'),
            initialValue: selected,
            isExpanded: true,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.category_outlined),
              errorText: _controller.materialError,
              hintText: 'Select waste material',
            ),
            items: materials.map((item) {
              return DropdownMenuItem<ValuationMaterialOption>(
                value: item,
                child: Text(
                  item.ratePerKg != null
                      ? '${item.name} (${item.currency} ${item.ratePerKg!.toStringAsFixed(2)}/kg)'
                      : item.name,
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: _controller.isCalculating
                ? null
                : _controller.selectMaterial,
          ),
          const SizedBox(height: 16),

          // 2. Quantity Input (kg)
          Text(
            'Quantity (kg)',
            style: TextStyle(
              fontSize: AppTypography.of(context).formLabel,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _quantityController,
            enabled: !_controller.isCalculating,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Enter weight in kg (e.g., 2.5)',
              prefixIcon: const Icon(Icons.scale_outlined),
              suffixText: 'kg',
              errorText: _controller.quantityError,
            ),
            onChanged: _controller.updateQuantity,
          ),

          // 3. Optional Condition / Quality Selector (only if backend supplies multipliers)
          if (_controller.showQualitySelector && selected != null) ...[
            const SizedBox(height: 16),
            Text(
              'Material Condition / Quality',
              style: TextStyle(
                fontSize: AppTypography.of(context).formLabel,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<QualityConditionOption>(
              key: ValueKey('quality_${_controller.selectedQuality?.id}'),
              initialValue: _controller.selectedQuality,
              isExpanded: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.verified_outlined),
              ),
              items: selected.qualityOptions.map((option) {
                return DropdownMenuItem<QualityConditionOption>(
                  value: option,
                  child: Text(
                    '${option.label} (×${option.multiplier.toStringAsFixed(2)})',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: _controller.isCalculating
                  ? null
                  : _controller.selectQuality,
            ),
          ],

          const SizedBox(height: 14),
          InkWell(
            onTap: () =>
                setState(() => _showAdvancedInputs = !_showAdvancedInputs),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showAdvancedInputs ? Icons.expand_less : Icons.expand_more,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Expenses, Contamination & Indicative Rate (Optional)',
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
          if (_showAdvancedInputs) ...[
            const SizedBox(height: 8),
            AdaptiveFormPair(
              first: TextField(
                controller: _transportController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Transport (INR)'),
                onChanged: _controller.updateTransportCost,
              ),
              second: TextField(
                controller: _laborController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Labor (INR)'),
                onChanged: _controller.updateLaborCost,
              ),
            ),
            const SizedBox(height: 10),
            AdaptiveFormPair(
              first: TextField(
                controller: _handlingController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Sorting/Handling (INR)',
                ),
                onChanged: _controller.updateHandlingCost,
              ),
              second: TextField(
                controller: _contaminationController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Contamination (%)',
                ),
                onChanged: _controller.updateContaminationPct,
              ),
            ),
            const SizedBox(height: 10),
            AdaptiveFormPair(
              first: TextField(
                controller: _gradeController,
                decoration: const InputDecoration(
                  labelText: 'Material Grade',
                  hintText: 'e.g., Clear PET',
                ),
                onChanged: _controller.updateGrade,
              ),
              second: TextField(
                controller: _manualRateController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Manual Rate (INR/kg)',
                  hintText: 'Indicative only',
                ),
                onChanged: _controller.updateManualRate,
              ),
            ),
          ],

          const SizedBox(height: 20),

          // 4. Calculate & Clear Buttons (responsive on narrow viewports)
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 310) {
                return Column(
                  children: [
                    AppButton(
                      text: _controller.isCalculating
                          ? 'Calculating...'
                          : 'Calculate Value',
                      icon: Icons.calculate_rounded,
                      isLoading: _controller.isCalculating,
                      onPressed: _controller.isCalculating
                          ? null
                          : _controller.calculateValue,
                    ),
                    const SizedBox(height: 10),
                    AppButton(
                      text: 'Clear',
                      icon: Icons.clear_rounded,
                      type: AppButtonType.outlined,
                      height: 48,
                      onPressed: _controller.isCalculating
                          ? null
                          : _handleClear,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: AppButton(
                      text: _controller.isCalculating
                          ? 'Calculating...'
                          : 'Calculate Value',
                      icon: Icons.calculate_rounded,
                      isLoading: _controller.isCalculating,
                      onPressed: _controller.isCalculating
                          ? null
                          : _controller.calculateValue,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 1,
                    child: AppButton(
                      text: 'Clear',
                      type: AppButtonType.outlined,
                      height: 50,
                      onPressed: _controller.isCalculating
                          ? null
                          : _handleClear,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildOutcomeSection() {
    switch (_controller.stage) {
      case ValuationStage.loadingCatalog:
      case ValuationStage.ready:
        return AppCard(
          padding: const EdgeInsets.all(20),
          backgroundColor: AppColors.secondaryLight.withValues(alpha: 0.45),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'How Valuation Works',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Select a recyclable material category and estimated weight to calculate an indicative value range using live verified market benchmarks.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Text(
                '• Final payout depends on verified digital weighing at handover.\n'
                '• Optional contamination, labor, and transport adjustments model real net return.\n'
                '• Compare direct pickup vs. pooling or auction returns in Smart Negotiation.',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        );

      case ValuationStage.calculating:
        return Semantics(
          liveRegion: true,
          label: 'Fetching backend pricing and calculating scrap value',
          child: AppCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Requesting valuation calculation from backend...',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).body,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

      case ValuationStage.result:
        final estimate = _controller.estimate;
        if (estimate == null) return const SizedBox.shrink();
        return Column(
          children: [
            ValuationResultCard(
              estimate: estimate,
              qualityOptions:
                  _controller.selectedMaterial?.qualityOptions ?? const [],
              onCalculateAnother: _handleCalculateAnother,
            ),
            const SizedBox(height: 12),
            AppButton(
              text: 'Compare Offers & Net Return (Smart Negotiation)',
              icon: Icons.trending_up_rounded,
              type: AppButtonType.outlined,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NegotiationScreen(
                      initialCategory:
                          _controller.selectedMaterial?.categoryId ??
                          widget.initialCategory,
                      initialQuantityKg: estimate.quantityKg,
                      initialGrade: estimate.grade,
                      initialTransportCost: double.tryParse(
                        _transportController.text.trim(),
                      ),
                      initialLaborCost: double.tryParse(
                        _laborController.text.trim(),
                      ),
                      initialHandlingCost: double.tryParse(
                        _handlingController.text.trim(),
                      ),
                      initialManualRate: estimate.isIndicativeManual
                          ? estimate.ratePerKg
                          : null,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            AppButton(
              text: 'Save Estimate Receipt (Estimate Only)',
              icon: Icons.receipt_long_outlined,
              type: AppButtonType.outlined,
              onPressed: () async {
                final svc = widget.paymentService ?? PaymentService.instance;
                try {
                  final receipt = await svc.issueValuationEstimateReceipt(
                    materialName: estimate.materialName,
                    weightKg: estimate.quantityKg,
                    indicativeRateInr: estimate.ratePerKg,
                    estimatedAmountInr: estimate.estimatedTotal,
                    grade: estimate.grade,
                  );
                  if (!context.mounted) return;
                  await showDigitalReceiptDialog(
                    context,
                    receipt,
                    paymentService: svc,
                  );
                } on PaymentApiException catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(e.message),
                      backgroundColor: AppColors.error,
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: 12),
            AppButton(
              text: 'Save & Post Scrap Listing',
              icon: Icons.inventory_2_outlined,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WasteListingsScreen(
                      prefillTitle: '${estimate.materialName} Bundle',
                      prefillCategory: estimate.materialName,
                      prefillWeightKg: estimate.quantityKg,
                      prefillScanId: widget.scanId,
                    ),
                  ),
                );
              },
            ),
            if (Navigator.of(context).canPop()) ...[
              const SizedBox(height: 8),
              AppButton(
                text: 'Back to Household Dashboard',
                icon: Icons.home_outlined,
                type: AppButtonType.text,
                onPressed: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            ],
          ],
        );

      case ValuationStage.pricingUnavailable:
        return AppCard(
          borderSide: BorderSide(
            color: AppColors.warning.withValues(alpha: 0.45),
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warningContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.cloud_off_rounded,
                      color: AppColors.warning,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Backend Pricing Currently Unavailable',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).cardHeading,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _controller.unavailableMessage ??
                                'No active scrap pricing service was found.',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textPrimary,
                              height: 1.35,
                            ),
                          ),
                          if (_controller.technicalDetail != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _controller.technicalDetail!,
                              style: TextStyle(
                                fontSize: AppTypography.of(context).caption,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'KabadiSetu does not display fabricated market prices or estimated totals when backend rate data is unavailable.',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              AppButton(
                text: 'Retry Calculation',
                icon: Icons.refresh_rounded,
                onPressed: _controller.calculateValue,
              ),
              const SizedBox(height: 10),
              AppButton(
                text: 'Enter Indicative Manual Rate',
                icon: Icons.edit_note_rounded,
                type: AppButtonType.outlined,
                onPressed: () {
                  setState(() => _showAdvancedInputs = true);
                },
              ),
              if (!AuthService.instance.isAuthenticated) ...[
                const SizedBox(height: 10),
                AppButton(
                  text: 'Estimate with Sample Reference Rates (Demo)',
                  icon: Icons.science_outlined,
                  type: AppButtonType.outlined,
                  onPressed: _controller.calculateSampleDemoEstimate,
                ),
              ],
            ],
          ),
        );

      case ValuationStage.error:
        return AppCard(
          borderSide: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.error,
                size: 30,
              ),
              const SizedBox(height: 10),
              Text(
                'Calculation Error',
                style: TextStyle(
                  fontSize: AppTypography.of(context).cardHeading,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _controller.errorMessage ?? 'Unable to compute valuation.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              AppButton(
                text: 'Retry',
                icon: Icons.refresh_rounded,
                onPressed: _controller.calculateValue,
              ),
            ],
          ),
        );
    }
  }
}
