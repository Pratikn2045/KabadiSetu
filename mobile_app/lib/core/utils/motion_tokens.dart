import 'package:flutter/widgets.dart';

/// Centralized animation durations, curves, and reduced-motion utilities for KabadiSetu V1.1.
class MotionDurations {
  MotionDurations._();

  static const Duration fast = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 280);
  static const Duration emphasis = Duration(milliseconds: 360);
  static const Duration scanBeam = Duration(milliseconds: 1600);
  static const Duration skeletonPulse = Duration(milliseconds: 1100);
}

class MotionCurves {
  MotionCurves._();

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve standard = Curves.easeInOutCubic;
}

class MotionHelper {
  MotionHelper._();

  /// Honors OS / platform reduced-motion accessibility preferences.
  static bool isReducedMotion(BuildContext context) {
    return MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  static Duration effectiveDuration(BuildContext context, Duration normal) {
    return isReducedMotion(context) ? Duration.zero : normal;
  }
}
