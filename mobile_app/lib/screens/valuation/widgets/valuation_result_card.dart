import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_typography.dart';
import '../../../models/valuation_models.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_card.dart';

/// Displays verified backend scrap valuation calculation details and disclaimer.
class ValuationResultCard extends StatelessWidget {
  final ValuationEstimate estimate;
  final List<QualityConditionOption> qualityOptions;
  final VoidCallback onCalculateAnother;

  const ValuationResultCard({
    super.key,
    required this.estimate,
    this.qualityOptions = const [],
    required this.onCalculateAnother,
  });

  String _formatTimestamp(DateTime dt) {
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
    return AppCard(
      padding: const EdgeInsets.all(18),
      borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (estimate.isSampleDemo) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.warningContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.science_outlined,
                    size: 17,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'SAMPLE DEMO ESTIMATE — Illustrative reference rate only (not live market pricing).',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (estimate.isIndicativeManual) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.warningContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.edit_note_rounded,
                    size: 18,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'INDICATIVE MANUAL RATE — Entered manually because verified live pricing was not available.',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          // Top Estimated Total Highlight Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(AppConstants.radiusMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estimated Total Value',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentOnPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${estimate.currency} ${estimate.estimatedTotal.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).mainHeading,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Formula: ${estimate.quantityKg.toStringAsFixed(2)} kg × ${estimate.currency} ${estimate.ratePerKg.toStringAsFixed(2)} / kg'
                  '${estimate.qualityMultiplier != null && estimate.qualityMultiplier != 1.0 ? ' × ${estimate.qualityMultiplier!.toStringAsFixed(2)}' : ''}',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).caption,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Breakdown Rows
          _ResultRow(
            label: 'Material',
            value: estimate.grade != null && estimate.grade!.isNotEmpty
                ? '${estimate.materialName} (${estimate.grade})'
                : estimate.materialName,
            icon: Icons.category_outlined,
          ),
          const Divider(color: AppColors.divider, height: 18),
          _ResultRow(
            label: 'Quantity',
            value: '${estimate.quantityKg.toStringAsFixed(2)} kg',
            icon: Icons.scale_outlined,
          ),
          const Divider(color: AppColors.divider, height: 18),
          _ResultRow(
            label: 'Price per kg',
            value:
                '${estimate.currency} ${estimate.ratePerKg.toStringAsFixed(2)} / kg',
            icon: Icons.currency_rupee_rounded,
          ),
          if (estimate.grossMaterialValue != null) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Gross Material Value',
              value:
                  '${estimate.currency} ${estimate.grossMaterialValue!.toStringAsFixed(2)}',
              icon: Icons.payments_outlined,
            ),
          ],
          if (estimate.qualityAdjustment != null &&
              estimate.qualityAdjustment != 0) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Quality Adjustment',
              value:
                  '${estimate.qualityAdjustment! >= 0 ? '+' : ''}${estimate.currency} ${estimate.qualityAdjustment!.toStringAsFixed(2)}',
              icon: Icons.tune_rounded,
            ),
          ],
          if (estimate.contaminationDeduction != null &&
              estimate.contaminationDeduction! > 0) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Contamination Deduction',
              value:
                  '-${estimate.currency} ${estimate.contaminationDeduction!.toStringAsFixed(2)}',
              icon: Icons.cleaning_services_outlined,
            ),
          ],
          if (estimate.totalExpenses != null &&
              estimate.totalExpenses! > 0) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Total Expenses (Transport/Labor/Sorting)',
              value:
                  '-${estimate.currency} ${estimate.totalExpenses!.toStringAsFixed(2)}',
              icon: Icons.local_shipping_outlined,
            ),
          ],
          if (estimate.estimatedNetReturn != null) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Estimated Net Return',
              value:
                  '${estimate.currency} ${estimate.estimatedNetReturn!.toStringAsFixed(2)}',
              icon: Icons.savings_outlined,
            ),
          ],
          if (estimate.netReturnPerKg != null) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Net Return per kg',
              value:
                  '${estimate.currency} ${estimate.netReturnPerKg!.toStringAsFixed(2)} / kg',
              icon: Icons.trending_up_rounded,
            ),
          ],
          if (estimate.breakEvenSellingPrice != null &&
              estimate.breakEvenPerKg != null &&
              (estimate.breakEvenSellingPrice! > 0 ||
                  (estimate.totalExpenses ?? 0) > 0)) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Break-Even Selling Price',
              value:
                  '${estimate.currency} ${estimate.breakEvenSellingPrice!.toStringAsFixed(2)} (${estimate.currency} ${estimate.breakEvenPerKg!.toStringAsFixed(2)}/kg)',
              icon: Icons.balance_rounded,
            ),
          ],
          if (estimate.qualityLabel != null) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Condition / Quality',
              value: estimate.qualityLabel!,
              icon: Icons.verified_outlined,
            ),
          ],
          const Divider(color: AppColors.divider, height: 18),
          _ResultRow(
            label: 'Pricing Source',
            value: estimate.pricingSource,
            icon: Icons.source_outlined,
          ),
          if (estimate.lastUpdated != null) ...[
            const Divider(color: AppColors.divider, height: 18),
            _ResultRow(
              label: 'Last Updated',
              value: _formatTimestamp(estimate.lastUpdated!),
              icon: Icons.schedule_rounded,
            ),
          ],
          if (qualityOptions.length > 1) ...[
            () {
              final mults = qualityOptions.map((q) => q.multiplier).toList()
                ..sort();
              final minVal = ValuationEstimate.computeTotal(
                quantityKg: estimate.quantityKg,
                ratePerKg: estimate.ratePerKg,
                qualityMultiplier: mults.first,
              );
              final maxVal = ValuationEstimate.computeTotal(
                quantityKg: estimate.quantityKg,
                ratePerKg: estimate.ratePerKg,
                qualityMultiplier: mults.last,
              );
              return Column(
                children: [
                  const Divider(color: AppColors.divider, height: 18),
                  _ResultRow(
                    label: 'Indicative Range (By Condition)',
                    value:
                        '${estimate.currency} ${minVal.toStringAsFixed(2)} – ${estimate.currency} ${maxVal.toStringAsFixed(2)}',
                    icon: Icons.compare_arrows_rounded,
                  ),
                ],
              );
            }(),
          ],
          const SizedBox(height: 16),

          // Estimate vs Verified Weighing Notice
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.secondaryLight.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.scale_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Estimate Only — Not Final Settlement: Calculated from entered weight (${estimate.quantityKg.toStringAsFixed(2)} kg) and backend/indicative rates. Final payout depends on verified physical scale weighing and inspection at pickup.',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).caption,
                      color: AppColors.textPrimary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Required Disclaimer
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    estimate.disclaimer ?? 'Disclaimer: Actual scrap rates vary by location, material quality, sorting condition, and local recycler.',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).caption,
                      color: AppColors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          AppButton(
            text: 'Calculate Another Estimate',
            icon: Icons.calculate_outlined,
            type: AppButtonType.outlined,
            onPressed: onCalculateAnother,
          ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _ResultRow({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: AppTypography.of(context).body,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
