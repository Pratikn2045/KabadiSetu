import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/app_strings.dart';
import '../../core/utils/local_storage.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/onboarding_item.dart';
import '../../widgets/app_button.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import 'widgets/onboarding_slide.dart';

/// Interactive onboarding walkthrough screen for KabadiSetu.
/// Designed to be fully responsive across small/large mobile screens, tablets, and web browsers.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<OnboardingItem> _slides = const [
    OnboardingItem(
      title: AppStrings.onboarding1Title,
      description: AppStrings.onboarding1Desc,
      icon: Icons.camera_alt_rounded,
    ),
    OnboardingItem(
      title: AppStrings.onboarding2Title,
      description: AppStrings.onboarding2Desc,
      icon: Icons.calculate_rounded,
    ),
    OnboardingItem(
      title: AppStrings.onboarding3Title,
      description: AppStrings.onboarding3Desc,
      icon: Icons.recycling_rounded,
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() {
      _currentPage = index;
    });
  }

  Future<void> _completeOnboarding() async {
    await LocalStorage.setHasSeenOnboarding(true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageTransitions.slideFadeRoute(const LoginScreen()),
    );
  }

  void _nextPage() {
    if (_currentPage < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _completeOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLastPage = _currentPage == _slides.length - 1;
    final screenHeight = MediaQuery.sizeOf(context).height;

    // Responsive padding and spacing for top & bottom bars
    final isCompact = screenHeight < 640;
    final topBarVerticalPadding = isCompact ? 8.0 : 12.0;
    final bottomBarBottomPadding = isCompact ? 16.0 : 24.0;
    final spacingBetweenDotsAndButtons = isCompact ? 16.0 : 22.0;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ResponsivePageContainer(
          desktopMaxWidth: 960,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              // Top Navigation Bar (Logo / Skip)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 20.0,
                  vertical: topBarVerticalPadding,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // App Brand Chip
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.eco_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'KabadiSetu',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Accessible >=48dp Skip action
                    if (!isLastPage)
                      TextButton(
                        onPressed: _completeOnboarding,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                          minimumSize: const Size(0, AppConstants.minTouchTarget),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                        ),
                        child: const Text(
                          AppStrings.skip,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 48, height: 48),
                  ],
                ),
              ),

              // PageView Content (Flexible & Responsive)
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: _onPageChanged,
                  itemCount: _slides.length,
                  itemBuilder: (context, index) {
                    return OnboardingSlide(
                      item: _slides[index],
                      index: index,
                    );
                  },
                ),
              ),

              // Bottom Navigation Area (Indicators + Buttons)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  10,
                  24,
                  bottomBarBottomPadding,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Animated Page Dot Indicators
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(
                        _slides.length,
                        (index) => _buildDot(index == _currentPage),
                      ),
                    ),
                    SizedBox(height: spacingBetweenDotsAndButtons),

                    // Action Buttons
                    if (isLastPage)
                      AppButton(
                        text: AppStrings.getStarted,
                        icon: Icons.arrow_forward_rounded,
                        onPressed: _completeOnboarding,
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            flex: 1,
                            child: AppButton(
                              text: AppStrings.skip,
                              type: AppButtonType.outlined,
                              onPressed: _completeOnboarding,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            flex: 2,
                            child: AppButton(
                              text: AppStrings.next,
                              icon: Icons.arrow_forward_rounded,
                              onPressed: _nextPage,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDot(bool isActive) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
      margin: const EdgeInsets.symmetric(horizontal: 4.0),
      height: 8.0,
      width: isActive ? 26.0 : 8.0,
      decoration: BoxDecoration(
        color: isActive ? AppColors.primary : AppColors.border,
        borderRadius: BorderRadius.circular(4.0),
      ),
    );
  }
}
