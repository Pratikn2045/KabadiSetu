import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/app_typography.dart';
import 'animated_primitives.dart';

enum AppButtonType {
  primary,
  secondary,
  outlined,
  text,
}

/// Versatile and accessible button component adhering to design specifications.
/// Keeps explicit full-width behavior for primary form CTAs while supporting `fullWidth: false`
/// for inline toolbars/Rows and honoring >=48dp touch target sizing.
class AppButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final AppButtonType type;
  final IconData? icon;
  final bool isLoading;
  final bool fullWidth;
  final double? width;
  final double height;
  final Color? customColor;
  final EdgeInsetsGeometry? customPadding;

  const AppButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.type = AppButtonType.primary,
    this.icon,
    this.isLoading = false,
    this.fullWidth = true,
    this.width,
    this.height = 50.0,
    this.customColor,
    this.customPadding,
  });

  @override
  Widget build(BuildContext context) {
    final typo = AppTypography.of(context);
    final effectiveHeight =
        height < AppConstants.minTouchTarget ? AppConstants.minTouchTarget : height;
    final resolvedWidth = width ?? (fullWidth ? double.infinity : null);

    if (type == AppButtonType.text) {
      final fg = customColor ?? AppColors.primary;
      return SizedBox(
        width: width,
        child: TextButton(
          onPressed: isLoading ? null : onPressed,
          style: TextButton.styleFrom(
            foregroundColor: fg,
            minimumSize: Size(0, effectiveHeight),
            padding: customPadding ??
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          child: _buildChild(fg, typo.buttonText),
        ),
      );
    }

    if (type == AppButtonType.outlined) {
      final fg = customColor ?? AppColors.primary;
      return PressableScale(
        enabled: onPressed != null && !isLoading,
        child: SizedBox(
          width: resolvedWidth,
          child: OutlinedButton(
            onPressed: isLoading ? null : onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: fg,
              minimumSize: Size(0, effectiveHeight),
              padding: customPadding ??
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              side: BorderSide(color: fg, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
              ),
            ),
            child: _buildChild(fg, typo.buttonText),
          ),
        ),
      );
    }

    // Primary or Secondary Elevated Button
    final isPrimary = type == AppButtonType.primary;
    final useGradient = isPrimary && customColor == null;
    final bg = customColor ?? (isPrimary ? AppColors.primary : AppColors.secondary);

    return PressableScale(
      enabled: onPressed != null && !isLoading,
      child: SizedBox(
        width: resolvedWidth,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppConstants.radiusMd),
            gradient: useGradient ? AppColors.primaryGradient : null,
            color: useGradient ? null : bg,
            boxShadow: onPressed == null
                ? null
                : [
                    BoxShadow(
                      color: bg.withValues(alpha: 0.24),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: ElevatedButton(
            onPressed: isLoading ? null : onPressed,
            style: ElevatedButton.styleFrom(
              minimumSize: Size(0, effectiveHeight),
              padding: customPadding ??
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
              ),
            ),
            child: _buildChild(Colors.white, typo.buttonText),
          ),
        ),
      ),
    );
  }

  Widget _buildChild(Color textColor, double fontSize) {
    if (isLoading) {
      return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation<Color>(textColor),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 19, color: textColor),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              color: textColor,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ],
    );
  }
}
