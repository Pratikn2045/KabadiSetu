import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';

enum ActivityCategory {
  plastic,
  metal,
  paper,
  glass,
  ewaste,
  organic,
}

/// Data model representing a recent waste classification or recycling action.
class RecentActivityItem {
  final String id;
  final String title;
  final double weightKg;
  final ActivityCategory category;
  final String timeAgo;
  final int pointsEarned;
  final String status;

  const RecentActivityItem({
    required this.id,
    required this.title,
    required this.weightKg,
    required this.category,
    required this.timeAgo,
    required this.pointsEarned,
    this.status = 'Sorted',
  });

  IconData get icon {
    switch (category) {
      case ActivityCategory.plastic:
        return Icons.local_drink_rounded;
      case ActivityCategory.metal:
        return Icons.inventory_2_rounded;
      case ActivityCategory.paper:
        return Icons.description_rounded;
      case ActivityCategory.glass:
        return Icons.wine_bar_rounded;
      case ActivityCategory.ewaste:
        return Icons.devices_other_rounded;
      case ActivityCategory.organic:
        return Icons.compost_rounded;
    }
  }

  Color get categoryColor {
    switch (category) {
      case ActivityCategory.plastic:
        return AppColors.primary;
      case ActivityCategory.metal:
        return const Color(0xFFE65100);
      case ActivityCategory.paper:
        return const Color(0xFF1976D2);
      case ActivityCategory.glass:
        return const Color(0xFF00897B);
      case ActivityCategory.ewaste:
        return const Color(0xFF6A1B9A);
      case ActivityCategory.organic:
        return const Color(0xFF558B2F);
    }
  }

  /// Sample demonstration records for Phase 2B.
  static const List<RecentActivityItem> demoActivities = [
    RecentActivityItem(
      id: 'demo_act_1',
      title: 'Plastic Bottle',
      weightKg: 1.2,
      category: ActivityCategory.plastic,
      timeAgo: 'Today, 10:30 AM',
      pointsEarned: 15,
      status: 'Recycled',
    ),
    RecentActivityItem(
      id: 'demo_act_2',
      title: 'Aluminium Can',
      weightKg: 0.5,
      category: ActivityCategory.metal,
      timeAgo: 'Yesterday, 4:15 PM',
      pointsEarned: 25,
      status: 'Valuated',
    ),
    RecentActivityItem(
      id: 'demo_act_3',
      title: 'Paper Waste',
      weightKg: 2.0,
      category: ActivityCategory.paper,
      timeAgo: 'Nov 21, 2:00 PM',
      pointsEarned: 20,
      status: 'Collected',
    ),
  ];
}

