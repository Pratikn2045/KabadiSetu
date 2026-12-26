import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Honest status chip clearly distinguishing verified/confirmed settlements from unverified claims.
class PaymentStatusBadge extends StatelessWidget {
  final String status;
  final String? signatureStatus;

  const PaymentStatusBadge({
    super.key,
    required this.status,
    this.signatureStatus,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = status.trim().toLowerCase();
    final (label, bg, fg, icon) = switch (normalized) {
      'verified' => (
        'GATEWAY VERIFIED',
        AppColors.successContainer,
        AppColors.primaryDark,
        Icons.verified_rounded,
      ),
      'counterparty_confirmed' || 'confirmed' || 'paid' => (
        'COUNTERPARTY CONFIRMED',
        AppColors.successContainer,
        AppColors.primaryDark,
        Icons.check_circle_outline_rounded,
      ),
      'partially_paid' || 'partial' => (
        'PARTIALLY SETTLED',
        AppColors.secondaryLight,
        AppColors.primaryDark,
        Icons.pie_chart_outline_rounded,
      ),
      'manually_reported' => (
        'MANUALLY REPORTED (UNVERIFIED)',
        AppColors.warningContainer,
        AppColors.warning,
        Icons.hourglass_top_rounded,
      ),
      'initiated' || 'pending' || 'created' => (
        normalized == 'pending' ? 'PENDING CONFIRMATION' : 'INITIATED',
        AppColors.surfaceVariant,
        AppColors.textSecondary,
        Icons.schedule_rounded,
      ),
      'failed' => (
        signatureStatus == 'invalid_signature' ? 'FAILED (INVALID SIG)' : 'FAILED',
        AppColors.errorContainer,
        AppColors.error,
        Icons.error_outline_rounded,
      ),
      'refunded' => (
        'REFUNDED',
        AppColors.errorContainer,
        AppColors.error,
        Icons.replay_rounded,
      ),
      'cancelled' => (
        'CANCELLED',
        AppColors.surfaceVariant,
        AppColors.textSecondary,
        Icons.cancel_outlined,
      ),
      'recorded' => (
        'RECORDED (AWAITING CONFIRMATION)',
        AppColors.warningContainer,
        AppColors.warning,
        Icons.receipt_long_outlined,
      ),
      _ => (
        normalized.toUpperCase(),
        AppColors.surfaceVariant,
        AppColors.textSecondary,
        Icons.info_outline_rounded,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: AppTypography.of(context).statusChip,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
