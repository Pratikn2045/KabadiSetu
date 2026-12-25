import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Loading placeholder while map markers or saved locations are loaded.
class MapLoadingState extends StatelessWidget {
  final double height;
  final String message;

  const MapLoadingState({
    super.key,
    this.height = 240,
    this.message = 'Loading map locations...',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderLight),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Non-blocking notice displayed when external map tiles fail to load offline.
class MapTileErrorBanner extends StatelessWidget {
  final String message;

  const MapTileErrorBanner({
    super.key,
    this.message =
        'Map tiles could not load (offline or restricted network). Marker coordinates and manual entry remain available.',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.warningContainer,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, size: 15, color: AppColors.warning),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: AppTypography.of(context).statusChip,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
