import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_constants.dart';
import 'animated_primitives.dart';

/// Reusable card component with visible Material ink ripples, borders, and press feedback.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final BorderSide? borderSide;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppConstants.spacingMd),
    this.margin,
    this.onTap,
    this.backgroundColor,
    this.borderSide,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppConstants.radiusMd);
    final inner = Padding(
      padding: padding,
      child: child,
    );

    final Widget surfaceCard = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: backgroundColor ?? AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: borderSide ??
              const BorderSide(color: AppColors.borderLight, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? inner
            : InkWell(
                onTap: onTap,
                borderRadius: radius,
                child: inner,
              ),
      ),
    );

    final cardWidget = onTap != null
        ? PressableScale(child: surfaceCard)
        : surfaceCard;

    if (margin != null) {
      return Padding(
        padding: margin!,
        child: cardWidget,
      );
    }

    return cardWidget;
  }
}
