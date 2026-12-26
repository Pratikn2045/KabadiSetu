import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../models/location_model.dart';

/// Privacy-aware marker pin differentiating exact pins from approximate areas.
class MapLocationMarker extends StatelessWidget {
  final KabadiMapMarkerData data;
  final bool selected;
  final VoidCallback? onTap;

  const MapLocationMarker({
    super.key,
    required this.data,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bool isApprox = data.isApproximate;
    final Color color = switch (data.roleTag) {
      'recycler' => const Color(0xFF00796B),
      'pickup' => const Color(0xFF5E35B1),
      'picker' => AppColors.secondary,
      _ => isApprox ? AppColors.warning : AppColors.primary,
    };

    final IconData icon = switch (data.roleTag) {
      'recycler' => Icons.factory_outlined,
      'pickup' => Icons.local_shipping_outlined,
      'picker' => Icons.add_location_alt_rounded,
      _ => isApprox ? Icons.radar_rounded : Icons.location_on_rounded,
    };

    return Semantics(
      button: onTap != null,
      label: '${data.title} (${data.precisionLabel})',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          scale: selected ? 1.18 : 1.0,
          duration: const Duration(milliseconds: 160),
          child: Tooltip(
            message: '${data.title}\n${data.precisionLabel}',
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isApprox ? color.withValues(alpha: 0.9) : color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? Colors.black87 : Colors.white,
                  width: selected ? 2.6 : 2.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: selected ? 8 : 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: data.sequenceNumber != null
                  ? Center(
                      child: Text(
                        '${data.sequenceNumber}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    )
                  : Icon(icon, color: Colors.white, size: 19),
            ),
          ),
        ),
      ),
    );
  }
}
