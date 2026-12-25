import 'package:flutter/material.dart';
import 'motion_tokens.dart';

/// Smooth, reduced-motion-aware custom page transitions for navigation.
class PageTransitions {
  PageTransitions._();

  /// Smooth fade and subtle upward slide route (zero-duration under reduced motion).
  static Route<T> slideFadeRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: MotionDurations.standard,
      reverseTransitionDuration: MotionDurations.fast,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MotionHelper.isReducedMotion(context)) {
          return child;
        }
        const begin = Offset(0.0, 0.04);
        const end = Offset.zero;

        final offsetAnimation = animation.drive(
          Tween(begin: begin, end: end)
              .chain(CurveTween(curve: MotionCurves.enter)),
        );
        final fadeAnimation = CurvedAnimation(
          parent: animation,
          curve: MotionCurves.enter,
        );

        return SlideTransition(
          position: offsetAnimation,
          child: FadeTransition(
            opacity: fadeAnimation,
            child: child,
          ),
        );
      },
    );
  }

  /// Subtle fade-only route transition (zero-duration under reduced motion).
  static Route<T> fadeRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: MotionDurations.emphasis,
      reverseTransitionDuration: MotionDurations.fast,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MotionHelper.isReducedMotion(context)) {
          return child;
        }
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: MotionCurves.standard,
          ),
          child: child,
        );
      },
    );
  }

  /// Canonical transition helper unifying route motion across screens.
  static Route<T> adaptiveRoute<T>(Widget page, {bool fadeOnly = false}) {
    return fadeOnly ? fadeRoute<T>(page) : slideFadeRoute<T>(page);
  }
}

