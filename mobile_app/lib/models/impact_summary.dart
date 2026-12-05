/// Environmental and reward metrics model for the user dashboard.
/// Structured to be replaced seamlessly with backend data in future phases.
class ImpactSummary {
  final double wasteRecycledKg;
  final double co2SavedKg;
  final int rewardPoints;
  final bool isDemo;

  const ImpactSummary({
    required this.wasteRecycledKg,
    required this.co2SavedKg,
    required this.rewardPoints,
    this.isDemo = true,
  });

  /// Demonstration default data for Phase 2B UI.
  static const ImpactSummary demo = ImpactSummary(
    wasteRecycledKg: 12.5,
    co2SavedKg: 8.2,
    rewardPoints: 120,
    isDemo: true,
  );

  factory ImpactSummary.fromJson(Map<String, dynamic> json) {
    return ImpactSummary(
      wasteRecycledKg: (json['waste_recycled_kg'] as num?)?.toDouble() ?? 0.0,
      co2SavedKg: (json['co2_saved_kg'] as num?)?.toDouble() ?? 0.0,
      rewardPoints: (json['reward_points'] as num?)?.toInt() ?? 0,
      isDemo: false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'waste_recycled_kg': wasteRecycledKg,
      'co2_saved_kg': co2SavedKg,
      'reward_points': rewardPoints,
      'is_demo': isDemo,
    };
  }
}

