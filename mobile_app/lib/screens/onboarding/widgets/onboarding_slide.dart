import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../models/onboarding_item.dart';
import 'onboarding_illustration.dart';

/// Single page slide view inside the onboarding walkthrough.
/// Uses LayoutBuilder and responsive scaling to ensure no overflow on any screen size.
class OnboardingSlide extends StatelessWidget {
  final OnboardingItem item;
  final int index;

  const OnboardingSlide({
    super.key,
    required this.item,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;

        // Proportional illustration sizing calculated from actual available height in PageView
        // Ensures illustration leaves sufficient breathing room for title and description
        final illustrationSize = (availableHeight * 0.44).clamp(160.0, 280.0);

        // Responsive vertical spacing
        final topSpacing = (availableHeight * 0.045).clamp(12.0, 26.0);
        final titleToDescSpacing = (availableHeight * 0.02).clamp(8.0, 14.0);

        // Adaptive font sizing for compact screens vs standard/tablet
        final isCompact = availableHeight < 460;
        final titleFontSize = isCompact ? 20.0 : 24.0;
        final descFontSize = isCompact ? 13.5 : 15.0;

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 4.0),
          child: ConstrainedBox(
            // When there is ample space, expand to availableHeight so content is perfectly centered
            constraints: BoxConstraints(
              minHeight: (availableHeight - 8.0).clamp(0.0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Illustration container
                OnboardingIllustration(
                  index: index,
                  size: illustrationSize,
                ),
                SizedBox(height: topSpacing),

                // Title
                Text(
                  item.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: titleFontSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: titleToDescSpacing),

                // Description
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Text(
                    item.description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: descFontSize,
                      color: AppColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
