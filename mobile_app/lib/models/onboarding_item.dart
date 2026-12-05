import 'package:flutter/material.dart';

/// Data model representing a slide in the onboarding walkthrough.
class OnboardingItem {
  final String title;
  final String description;
  final IconData icon;
  final Widget? customIllustration;

  const OnboardingItem({
    required this.title,
    required this.description,
    required this.icon,
    this.customIllustration,
  });
}

