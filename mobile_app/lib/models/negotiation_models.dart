/// Typed Dart models for Phase 6 Smart Negotiation & 3-Channel Net-Return Optimization.
///
/// Mirrors `backend/app/schemas/negotiation.py` with Decimal-safe numeric parsing.
class BuyerQuoteInputModel {
  final String buyerName;
  final double offeredRatePerKg;
  final bool doorstepPickup;
  final double extraDeductionInr;
  final String? notes;

  const BuyerQuoteInputModel({
    required this.buyerName,
    required this.offeredRatePerKg,
    this.doorstepPickup = false,
    this.extraDeductionInr = 0.0,
    this.notes,
  });

  Map<String, dynamic> toJson() {
    return {
      'buyer_name': buyerName.trim(),
      'offered_rate_per_kg': offeredRatePerKg.toStringAsFixed(2),
      'doorstep_pickup': doorstepPickup,
      'extra_deduction_inr': extraDeductionInr.toStringAsFixed(2),
      if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
    };
  }
}

class OfferNetComparison {
  final String optionId;
  final String buyerName;
  final String offerSource;
  final bool doorstepPickup;
  final double offeredRatePerKg;
  final double quantityKg;
  final double grossAmount;
  final double qualityDeduction;
  final double transportAndExpenses;
  final double estimatedNetReturn;
  final double netReturnPerKg;
  final double differenceVsBest;
  final bool isBestOption;
  final bool isIndicativeOnly;
  final String? notes;

  const OfferNetComparison({
    required this.optionId,
    required this.buyerName,
    required this.offerSource,
    required this.doorstepPickup,
    required this.offeredRatePerKg,
    required this.quantityKg,
    required this.grossAmount,
    required this.qualityDeduction,
    required this.transportAndExpenses,
    required this.estimatedNetReturn,
    required this.netReturnPerKg,
    required this.differenceVsBest,
    this.isBestOption = false,
    this.isIndicativeOnly = false,
    this.notes,
  });

  static double _num(dynamic value, [double fallback = 0.0]) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? fallback;
  }

  factory OfferNetComparison.fromJson(Map<String, dynamic> json) {
    return OfferNetComparison(
      optionId: (json['option_id'] as String?) ?? '',
      buyerName: (json['buyer_name'] as String?) ?? 'Buyer',
      offerSource: (json['offer_source'] as String?) ?? 'buyer_quote',
      doorstepPickup: (json['doorstep_pickup'] as bool?) ?? false,
      offeredRatePerKg: _num(json['offered_rate_per_kg']),
      quantityKg: _num(json['quantity_kg']),
      grossAmount: _num(json['gross_amount']),
      qualityDeduction: _num(json['quality_deduction']),
      transportAndExpenses: _num(json['transport_and_expenses']),
      estimatedNetReturn: _num(json['estimated_net_return']),
      netReturnPerKg: _num(json['net_return_per_kg']),
      differenceVsBest: _num(json['difference_vs_best']),
      isBestOption: (json['is_best_option'] as bool?) ?? false,
      isIndicativeOnly: (json['is_indicative_only'] as bool?) ?? false,
      notes: json['notes'] as String?,
    );
  }
}

class ChannelNetReturn {
  final String channel;
  final String channelLabel;
  final bool eligible;
  final String? eligibilityReason;
  final String? referenceId;
  final String? referenceLabel;
  final double? rateUsedPerKg;
  final double quantityKg;
  final double grossAmount;
  final double qualityDeductions;
  final double totalExpenses;
  final double estimatedNetReturn;
  final double netReturnPerKg;
  final double differenceVsBest;
  final bool isRecommended;
  final String explanation;

  const ChannelNetReturn({
    required this.channel,
    required this.channelLabel,
    required this.eligible,
    this.eligibilityReason,
    this.referenceId,
    this.referenceLabel,
    this.rateUsedPerKg,
    required this.quantityKg,
    required this.grossAmount,
    required this.qualityDeductions,
    required this.totalExpenses,
    required this.estimatedNetReturn,
    required this.netReturnPerKg,
    required this.differenceVsBest,
    this.isRecommended = false,
    required this.explanation,
  });

  static double? _nullableNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  factory ChannelNetReturn.fromJson(Map<String, dynamic> json) {
    return ChannelNetReturn(
      channel: (json['channel'] as String?) ?? 'sell_individually',
      channelLabel: (json['channel_label'] as String?) ?? 'Sell Individually',
      eligible: (json['eligible'] as bool?) ?? true,
      eligibilityReason: json['eligibility_reason'] as String?,
      referenceId: json['reference_id'] as String?,
      referenceLabel: json['reference_label'] as String?,
      rateUsedPerKg: _nullableNum(json['rate_used_per_kg']),
      quantityKg: OfferNetComparison._num(json['quantity_kg']),
      grossAmount: OfferNetComparison._num(json['gross_amount']),
      qualityDeductions: OfferNetComparison._num(json['quality_deductions']),
      totalExpenses: OfferNetComparison._num(json['total_expenses']),
      estimatedNetReturn: OfferNetComparison._num(json['estimated_net_return']),
      netReturnPerKg: OfferNetComparison._num(json['net_return_per_kg']),
      differenceVsBest: OfferNetComparison._num(json['difference_vs_best']),
      isRecommended: (json['is_recommended'] as bool?) ?? false,
      explanation: (json['explanation'] as String?) ?? '',
    );
  }
}

class NegotiationRangeModel {
  final double? benchmarkRatePerKg;
  final String? benchmarkSource;
  final bool benchmarkIsIndicative;
  final DateTime? benchmarkLastUpdated;
  final double breakEvenPerKg;
  final double? bestOfferedRatePerKg;
  final double? recommendedMinAcceptablePerKg;
  final double? recommendedTargetPerKg;
  final double? recommendedStretchPerKg;
  final double? acceptVsCounterImpactInr;
  final String acceptVsRejectSummary;
  final List<String> reasons;

  const NegotiationRangeModel({
    this.benchmarkRatePerKg,
    this.benchmarkSource,
    this.benchmarkIsIndicative = false,
    this.benchmarkLastUpdated,
    required this.breakEvenPerKg,
    this.bestOfferedRatePerKg,
    this.recommendedMinAcceptablePerKg,
    this.recommendedTargetPerKg,
    this.recommendedStretchPerKg,
    this.acceptVsCounterImpactInr,
    required this.acceptVsRejectSummary,
    this.reasons = const [],
  });

  factory NegotiationRangeModel.fromJson(Map<String, dynamic> json) {
    final updatedStr = json['benchmark_last_updated'] as String?;
    final rawReasons = json['reasons'];
    return NegotiationRangeModel(
      benchmarkRatePerKg:
          ChannelNetReturn._nullableNum(json['benchmark_rate_per_kg']),
      benchmarkSource: json['benchmark_source'] as String?,
      benchmarkIsIndicative:
          (json['benchmark_is_indicative'] as bool?) ?? false,
      benchmarkLastUpdated:
          updatedStr != null ? DateTime.tryParse(updatedStr) : null,
      breakEvenPerKg: OfferNetComparison._num(json['break_even_per_kg']),
      bestOfferedRatePerKg:
          ChannelNetReturn._nullableNum(json['best_offered_rate_per_kg']),
      recommendedMinAcceptablePerKg: ChannelNetReturn._nullableNum(
        json['recommended_min_acceptable_per_kg'],
      ),
      recommendedTargetPerKg:
          ChannelNetReturn._nullableNum(json['recommended_target_per_kg']),
      recommendedStretchPerKg:
          ChannelNetReturn._nullableNum(json['recommended_stretch_per_kg']),
      acceptVsCounterImpactInr:
          ChannelNetReturn._nullableNum(json['accept_vs_counter_impact_inr']),
      acceptVsRejectSummary:
          (json['accept_vs_reject_summary'] as String?) ?? '',
      reasons: rawReasons is List
          ? rawReasons.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class NegotiationRecommendRequestModel {
  final String materialCategory;
  final double quantity;
  final String unit;
  final String? grade;
  final String quality;
  final String? city;
  final String sellerContext;
  final String? wasteListingId;
  final String? collectorInventoryItemId;
  final String? scrapPoolId;
  final String? auctionId;
  final double transportCost;
  final double laborCost;
  final double handlingSortingCost;
  final double platformCharge;
  final double otherExpenses;
  final double contaminationDeductionPct;
  final double poolTransportCost;
  final double poolHandlingCost;
  final double poolOperationalFee;
  final double expectedPoolRateBonusPerKg;
  final double? manualBenchmarkRatePerKg;
  final List<BuyerQuoteInputModel> customOffers;

  const NegotiationRecommendRequestModel({
    required this.materialCategory,
    required this.quantity,
    this.unit = 'kg',
    this.grade,
    this.quality = 'clean',
    this.city,
    this.sellerContext = 'household',
    this.wasteListingId,
    this.collectorInventoryItemId,
    this.scrapPoolId,
    this.auctionId,
    this.transportCost = 0.0,
    this.laborCost = 0.0,
    this.handlingSortingCost = 0.0,
    this.platformCharge = 0.0,
    this.otherExpenses = 0.0,
    this.contaminationDeductionPct = 0.0,
    this.poolTransportCost = 0.0,
    this.poolHandlingCost = 0.0,
    this.poolOperationalFee = 0.0,
    this.expectedPoolRateBonusPerKg = 0.0,
    this.manualBenchmarkRatePerKg,
    this.customOffers = const [],
  });

  Map<String, dynamic> toJson() {
    return {
      'material_category': materialCategory.trim().toLowerCase(),
      'quantity': quantity.toStringAsFixed(3),
      'unit': unit,
      if (grade != null && grade!.trim().isNotEmpty) 'grade': grade!.trim(),
      'quality': quality,
      if (city != null && city!.trim().isNotEmpty) 'city': city!.trim(),
      'seller_context': sellerContext,
      if (wasteListingId != null && wasteListingId!.trim().isNotEmpty)
        'waste_listing_id': wasteListingId!.trim(),
      if (collectorInventoryItemId != null &&
          collectorInventoryItemId!.trim().isNotEmpty)
        'collector_inventory_item_id': collectorInventoryItemId!.trim(),
      if (scrapPoolId != null && scrapPoolId!.trim().isNotEmpty)
        'scrap_pool_id': scrapPoolId!.trim(),
      if (auctionId != null && auctionId!.trim().isNotEmpty)
        'auction_id': auctionId!.trim(),
      'transport_cost': transportCost.toStringAsFixed(2),
      'labor_cost': laborCost.toStringAsFixed(2),
      'handling_sorting_cost': handlingSortingCost.toStringAsFixed(2),
      'platform_charge': platformCharge.toStringAsFixed(2),
      'other_expenses': otherExpenses.toStringAsFixed(2),
      'contamination_deduction_pct':
          contaminationDeductionPct.toStringAsFixed(2),
      'pool_transport_cost': poolTransportCost.toStringAsFixed(2),
      'pool_handling_cost': poolHandlingCost.toStringAsFixed(2),
      'pool_operational_fee': poolOperationalFee.toStringAsFixed(2),
      'expected_pool_rate_bonus_per_kg':
          expectedPoolRateBonusPerKg.toStringAsFixed(2),
      if (manualBenchmarkRatePerKg != null)
        'manual_benchmark_rate_per_kg':
            manualBenchmarkRatePerKg!.toStringAsFixed(2),
      'custom_offers': customOffers.map((e) => e.toJson()).toList(),
    };
  }
}

class NegotiationRecommendResponseModel {
  final bool advisoryOnly;
  final String materialCategory;
  final double quantityKg;
  final String? grade;
  final String quality;
  final String? bestNetOptionLabel;
  final double? bestEstimatedNetReturn;
  final List<OfferNetComparison> offerComparisons;
  final List<ChannelNetReturn> channelComparisons;
  final NegotiationRangeModel negotiation;
  final String disclaimer;

  const NegotiationRecommendResponseModel({
    this.advisoryOnly = true,
    required this.materialCategory,
    required this.quantityKg,
    this.grade,
    required this.quality,
    this.bestNetOptionLabel,
    this.bestEstimatedNetReturn,
    this.offerComparisons = const [],
    this.channelComparisons = const [],
    required this.negotiation,
    required this.disclaimer,
  });

  factory NegotiationRecommendResponseModel.fromJson(Map<String, dynamic> json) {
    final rawOffers = json['offer_comparisons'];
    final rawChannels = json['channel_comparisons'];
    final rawNeg = json['negotiation'];
    return NegotiationRecommendResponseModel(
      advisoryOnly: (json['advisory_only'] as bool?) ?? true,
      materialCategory: (json['material_category'] as String?) ?? 'plastic',
      quantityKg: OfferNetComparison._num(json['quantity_kg']),
      grade: json['grade'] as String?,
      quality: (json['quality'] as String?) ?? 'clean',
      bestNetOptionLabel: json['best_net_option_label'] as String?,
      bestEstimatedNetReturn:
          ChannelNetReturn._nullableNum(json['best_estimated_net_return']),
      offerComparisons: rawOffers is List
          ? rawOffers
              .whereType<Map<String, dynamic>>()
              .map(OfferNetComparison.fromJson)
              .toList()
          : const [],
      channelComparisons: rawChannels is List
          ? rawChannels
              .whereType<Map<String, dynamic>>()
              .map(ChannelNetReturn.fromJson)
              .toList()
          : const [],
      negotiation: rawNeg is Map<String, dynamic>
          ? NegotiationRangeModel.fromJson(rawNeg)
          : const NegotiationRangeModel(
              breakEvenPerKg: 0.0,
              acceptVsRejectSummary: 'No recommendation data available.',
            ),
      disclaimer: (json['disclaimer'] as String?) ??
          'Advisory estimate only. Final acceptance remains with the user.',
    );
  }
}
