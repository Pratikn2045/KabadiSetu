import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/motion_tokens.dart';

/// Animated AI scanning beam overlay displayed while waste analysis is running.
/// Uses RepaintBoundary + Transform.translate and honors reduced-motion settings.
class ScanningOverlay extends StatefulWidget {
  final String statusText;

  const ScanningOverlay({
    super.key,
    this.statusText = 'Submitting image to backend...',
  });

  @override
  State<ScanningOverlay> createState() => _ScanningOverlayState();
}

class _ScanningOverlayState extends State<ScanningOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: MotionDurations.scanBeam,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MotionHelper.isReducedMotion(context)) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MotionHelper.isReducedMotion(context);
    final staticBeam = Container(
      height: 3,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.transparent,
            AppColors.accent,
            Colors.white,
            AppColors.accent,
            Colors.transparent,
          ],
        ),
      ),
    );

    return Semantics(
      liveRegion: true,
      label: widget.statusText,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            color: AppColors.primaryDark.withValues(alpha: 0.45),
          ),

          if (!reducedMotion)
            RepaintBoundary(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final travel = (constraints.maxHeight - 24).clamp(40.0, 400.0);
                  return AnimatedBuilder(
                    animation: _controller,
                    child: staticBeam,
                    builder: (context, child) {
                      final dy = 12 + (_controller.value * travel);
                      return Align(
                        alignment: Alignment.topCenter,
                        child: Transform.translate(
                          offset: Offset(0, dy),
                          child: child,
                        ),
                      );
                    },
                  );
                },
              ),
            ),

          // Corner frame brackets + central status pill
          Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.accent.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppColors.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        widget.statusText,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: AppTypography.of(context).secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
    );
  }
}
