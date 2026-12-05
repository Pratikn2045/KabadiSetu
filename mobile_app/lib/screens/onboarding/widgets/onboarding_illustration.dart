import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

/// Vector-style illustrations constructed with native Flutter widgets and CustomPainters.
/// Guarantees offline availability, responsiveness, and crisp rendering on any resolution.
class OnboardingIllustration extends StatelessWidget {
  final int index;
  final double size;

  const OnboardingIllustration({
    super.key,
    required this.index,
    this.size = 280.0,
  });

  @override
  Widget build(BuildContext context) {
    switch (index) {
      case 0:
        return _buildSmartScanIllustration();
      case 1:
        return _buildScrapValuationIllustration();
      case 2:
      default:
        return _buildRecycleCommunityIllustration();
    }
  }

  /// Screen 1: Identify Waste Smartly (AI Camera + Object Recognition)
  Widget _buildSmartScanIllustration() {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Background soft organic circle
          Container(
            width: size * 0.9,
            height: size * 0.9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.secondaryLight.withValues(alpha: 0.6),
            ),
          ),
          // Tech Scanning Radar Ring
          Container(
            width: size * 0.72,
            height: size * 0.72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.secondary.withValues(alpha: 0.3),
                width: 2,
              ),
            ),
          ),
          // Viewfinder Frame (Camera Scanner)
          Container(
            width: size * 0.65,
            height: size * 0.65,
            padding: EdgeInsets.all((size * 0.04).clamp(6.0, 12.0)),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular((size * 0.09).clamp(16.0, 24.0)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Scanned Waste Item Icon
                Icon(
                  Icons.local_drink_rounded,
                  size: size * 0.28,
                  color: AppColors.primary,
                ),
                // Corner Brackets for Viewfinder
                Positioned(
                  top: 0,
                  left: 0,
                  child: _CornerBracket(isTop: true, isLeft: true, size: size),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: _CornerBracket(isTop: true, isLeft: false, size: size),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  child: _CornerBracket(isTop: false, isLeft: true, size: size),
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: _CornerBracket(isTop: false, isLeft: false, size: size),
                ),
              ],
            ),
          ),
          // Floating AI Tag Badge (Top Right)
          Positioned(
            top: size * 0.05,
            right: size * 0.02,
            child: _FloatingBadge(
              icon: Icons.auto_awesome,
              label: 'PET Plastic • 98%',
              color: AppColors.primary,
              parentSize: size,
            ),
          ),
          // Floating Category Badge (Bottom Left)
          Positioned(
            bottom: size * 0.05,
            left: size * 0.02,
            child: _FloatingBadge(
              icon: Icons.check_circle_outline,
              label: '100% Recyclable',
              color: AppColors.secondary,
              parentSize: size,
            ),
          ),
        ],
      ),
    );
  }

  /// Screen 2: Discover Scrap Value (Valuation + Coin + Weights)
  Widget _buildScrapValuationIllustration() {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Background soft circular aura
          Container(
            width: size * 0.9,
            height: size * 0.9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accentLight.withValues(alpha: 0.7),
            ),
          ),
          // Digital Scale Base Container
          Container(
            width: size * 0.70,
            height: size * 0.62,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular((size * 0.09).clamp(16.0, 24.0)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Scrap material pile icon
                  Icon(
                    Icons.inventory_2_rounded,
                    size: size * 0.24,
                    color: AppColors.secondary,
                  ),
                  SizedBox(height: (size * 0.03).clamp(4.0, 8.0)),
                  // Digital readout bar
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.scale_rounded,
                          size: (size * 0.06).clamp(13.0, 16.0),
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '12.5 kg Sorted Scrap',
                          style: TextStyle(
                            fontSize: (size * 0.045).clamp(11.0, 13.5),
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Floating Rupee / Payout Badge (Top Left)
          Positioned(
            top: size * 0.05,
            left: size * 0.02,
            child: _FloatingBadge(
              icon: Icons.currency_rupee_rounded,
              label: 'Est. ₹ 275.00',
              color: AppColors.primary,
              parentSize: size,
            ),
          ),
          // Floating Scrap Rates Badge (Bottom Right)
          Positioned(
            bottom: size * 0.05,
            right: size * 0.02,
            child: _FloatingBadge(
              icon: Icons.trending_up_rounded,
              label: 'Live Scrap Rates',
              color: AppColors.secondary,
              parentSize: size,
            ),
          ),
        ],
      ),
    );
  }

  /// Screen 3: Recycle With KabadiSetu (Collector + Community + Impact)
  Widget _buildRecycleCommunityIllustration() {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Background soft circular aura
          Container(
            width: size * 0.9,
            height: size * 0.9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.secondaryLight.withValues(alpha: 0.6),
            ),
          ),
          // Central Eco Hub card
          Container(
            width: size * 0.70,
            height: size * 0.65,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular((size * 0.09).clamp(16.0, 24.0)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.local_shipping_rounded,
                      size: size * 0.22,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(height: (size * 0.03).clamp(4.0, 8.0)),
                  Text(
                    'Doorstep Scrap Pickup',
                    style: TextStyle(
                      fontSize: (size * 0.046).clamp(11.5, 14.5),
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Verified Kabadiwalas',
                    style: TextStyle(
                      fontSize: (size * 0.036).clamp(10.0, 12.0),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Floating Green Impact Badge (Top Right)
          Positioned(
            top: size * 0.05,
            right: size * 0.02,
            child: _FloatingBadge(
              icon: Icons.eco_rounded,
              label: '+50 Eco Points',
              color: AppColors.secondary,
              parentSize: size,
            ),
          ),
          // Floating Zero Waste Badge (Bottom Left)
          Positioned(
            bottom: size * 0.05,
            left: size * 0.02,
            child: _FloatingBadge(
              icon: Icons.public_rounded,
              label: 'Zero Landfill Goal',
              color: AppColors.primary,
              parentSize: size,
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final double parentSize;

  const _FloatingBadge({
    required this.icon,
    required this.label,
    required this.color,
    required this.parentSize,
  });

  @override
  Widget build(BuildContext context) {
    final isCompact = parentSize < 220;
    final hPadding = isCompact ? 8.0 : 11.0;
    final vPadding = isCompact ? 4.5 : 6.5;
    final iconSize = isCompact ? 13.0 : 15.0;
    final fontSize = isCompact ? 10.0 : 11.5;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: hPadding, vertical: vPadding),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.14),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: iconSize, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CornerBracket extends StatelessWidget {
  final bool isTop;
  final bool isLeft;
  final double size;

  const _CornerBracket({
    required this.isTop,
    required this.isLeft,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final bracketLength = (size * 0.065).clamp(12.0, 18.0);
    const borderWidth = 2.5;

    return Container(
      width: bracketLength,
      height: bracketLength,
      decoration: BoxDecoration(
        border: Border(
          top: isTop
              ? const BorderSide(color: AppColors.secondary, width: borderWidth)
              : BorderSide.none,
          bottom: !isTop
              ? const BorderSide(color: AppColors.secondary, width: borderWidth)
              : BorderSide.none,
          left: isLeft
              ? const BorderSide(color: AppColors.secondary, width: borderWidth)
              : BorderSide.none,
          right: !isLeft
              ? const BorderSide(color: AppColors.secondary, width: borderWidth)
              : BorderSide.none,
        ),
      ),
    );
  }
}
