import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';

/// Custom vector logo representing recycling, sustainability, and AI technology.
class AppLogo extends StatelessWidget {
  final double size;
  final bool showText;
  final bool isLightMode;

  const AppLogo({
    super.key,
    this.size = 96.0,
    this.showText = false,
    this.isLightMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = isLightMode ? AppColors.textWhite : AppColors.textPrimary;
    final subtextColor = isLightMode ? AppColors.accentLight : AppColors.textSecondary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF2E9D68),
                Color(0xFF176B45),
                Color(0xFF0F4A2F),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: (isLightMode
                    ? Colors.black.withValues(alpha: 0.3)
                    : AppColors.primary.withValues(alpha: 0.25)),
                blurRadius: size * 0.25,
                offset: Offset(0, size * 0.08),
              ),
            ],
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.6),
              width: size * 0.03,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outer AI orbital ring
              Container(
                width: size * 0.82,
                height: size * 0.82,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                    width: 1.5,
                  ),
                ),
              ),
              // AI Neural Nodes (Small dots)
              Positioned(
                top: size * 0.16,
                right: size * 0.22,
                child: Container(
                  width: size * 0.08,
                  height: size * 0.08,
                  decoration: const BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Positioned(
                bottom: size * 0.20,
                left: size * 0.20,
                child: Container(
                  width: size * 0.06,
                  height: size * 0.06,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              // Central Eco Recycling & Leaf Icon
              Icon(
                Icons.recycling_rounded,
                size: size * 0.52,
                color: Colors.white,
              ),
              Positioned(
                bottom: size * 0.26,
                right: size * 0.24,
                child: Icon(
                  Icons.eco_rounded,
                  size: size * 0.26,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
        if (showText) ...[
          const SizedBox(height: 14),
          Text(
            'KabadiSetu',
            style: TextStyle(
              fontSize: size * 0.30,
              fontWeight: FontWeight.bold,
              color: textColor,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Turn Waste Into Worth.',
            style: TextStyle(
              fontSize: size * 0.14,
              fontWeight: FontWeight.w500,
              color: subtextColor,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ],
    );
  }
}
