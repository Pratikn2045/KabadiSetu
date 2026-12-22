import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../models/waste_detection_result.dart';

/// Renders the uploaded image with aspect-ratio-aligned YOLOv8 bounding boxes.
///
/// Uses [AspectRatio] matching `imageWidth / imageHeight` so pixel bounding-box
/// coordinates map 1:1 onto the rendered image across mobile and web viewports.
class DetectionBoundingBoxOverlay extends StatelessWidget {
  final Uint8List imageBytes;
  final List<DetectedWasteObject> detections;
  final int selectedIndex;
  final int? imageWidth;
  final int? imageHeight;
  final ValueChanged<int>? onSelectDetection;

  const DetectionBoundingBoxOverlay({
    super.key,
    required this.imageBytes,
    required this.detections,
    required this.selectedIndex,
    this.imageWidth,
    this.imageHeight,
    this.onSelectDetection,
  });

  bool get _hasValidDimensions =>
      imageWidth != null &&
      imageHeight != null &&
      imageWidth! > 0 &&
      imageHeight! > 0;

  @override
  Widget build(BuildContext context) {
    if (!_hasValidDimensions) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 320),
          color: AppColors.surfaceVariant,
          child: Image.memory(imageBytes, fit: BoxFit.contain),
        ),
      );
    }

    final aspectRatio = imageWidth! / imageHeight!;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF0E1D15),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scaleX = constraints.maxWidth / imageWidth!;
                final scaleY = constraints.maxHeight / imageHeight!;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) =>
                      _handleTap(details.localPosition, scaleX, scaleY),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        imageBytes,
                        fit: BoxFit.fill,
                      ),
                      if (detections.isNotEmpty)
                        CustomPaint(
                          painter: _DetectionBoxesPainter(
                            detections: detections,
                            selectedIndex: selectedIndex,
                            scaleX: scaleX,
                            scaleY: scaleY,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _handleTap(Offset tapPosition, double scaleX, double scaleY) {
    if (onSelectDetection == null || detections.isEmpty) return;

    // Prefer selected or topmost detection containing the tapped coordinate.
    for (int i = 0; i < detections.length; i++) {
      final bbox = detections[i].bbox;
      if (bbox == null) continue;
      final rect = Rect.fromLTRB(
        bbox.x1 * scaleX,
        bbox.y1 * scaleY,
        bbox.x2 * scaleX,
        bbox.y2 * scaleY,
      );
      if (rect.contains(tapPosition)) {
        onSelectDetection!(i);
        return;
      }
    }
  }
}

class _DetectionBoxesPainter extends CustomPainter {
  final List<DetectedWasteObject> detections;
  final int selectedIndex;
  final double scaleX;
  final double scaleY;

  _DetectionBoxesPainter({
    required this.detections,
    required this.selectedIndex,
    required this.scaleX,
    required this.scaleY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Draw unselected boxes first, then selected box on top for clarity.
    for (int i = 0; i < detections.length; i++) {
      if (i != selectedIndex) {
        _drawBox(canvas, size, detections[i], isSelected: false);
      }
    }
    if (selectedIndex >= 0 && selectedIndex < detections.length) {
      _drawBox(canvas, size, detections[selectedIndex], isSelected: true);
    }
  }

  void _drawBox(
    Canvas canvas,
    Size canvasSize,
    DetectedWasteObject detection, {
    required bool isSelected,
  }) {
    final bbox = detection.bbox;
    if (bbox == null) return;

    final left = (bbox.x1 * scaleX).clamp(0.0, canvasSize.width);
    final top = (bbox.y1 * scaleY).clamp(0.0, canvasSize.height);
    final right = (bbox.x2 * scaleX).clamp(0.0, canvasSize.width);
    final bottom = (bbox.y2 * scaleY).clamp(0.0, canvasSize.height);

    final rect = Rect.fromLTRB(left, top, right, bottom);
    if (rect.width <= 1 || rect.height <= 1) return;

    final Color strokeColor =
        isSelected ? AppColors.accent : Colors.white.withValues(alpha: 0.72);
    final double strokeWidth = isSelected ? 2.8 : 1.5;

    if (isSelected) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()..color = AppColors.accent.withValues(alpha: 0.14),
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    // Draw label pill for selected box (or all boxes if <= 3)
    if (isSelected || detections.length <= 3) {
      final labelText =
          '${detection.displayLabel} ${detection.formattedConfidence}';
      final textPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: TextStyle(
            color: isSelected ? AppColors.primaryDark : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: (canvasSize.width - 8).clamp(40.0, canvasSize.width));

      const padH = 6.0;
      const padV = 3.0;
      final pillW = textPainter.width + padH * 2;
      final pillH = textPainter.height + padV * 2;
      final pillTop = (top - pillH - 2) >= 0 ? (top - pillH - 2) : top + 2;
      final pillLeft = left.clamp(0.0, (canvasSize.width - pillW).clamp(0.0, canvasSize.width));

      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(pillLeft, pillTop, pillW, pillH),
        const Radius.circular(6),
      );

      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = isSelected
              ? AppColors.accent
              : Colors.black.withValues(alpha: 0.65),
      );
      textPainter.paint(canvas, Offset(pillLeft + padH, pillTop + padV));
    }
  }

  @override
  bool shouldRepaint(covariant _DetectionBoxesPainter oldDelegate) {
    return selectedIndex != oldDelegate.selectedIndex ||
        detections != oldDelegate.detections ||
        scaleX != oldDelegate.scaleX ||
        scaleY != oldDelegate.scaleY;
  }
}
