import 'waste_detection_result.dart';

/// Optional material condition / quality tier supplied by backend pricing logic.
class QualityConditionOption {
  final String id;
  final String label;
  final double multiplier;

  const QualityConditionOption({
    required this.id,
    required this.label,
    required this.multiplier,
  });

  factory QualityConditionOption.fromJson(Map<String, dynamic> json) {
    return QualityConditionOption(
      id: (json['id'] as String?) ?? 'standard',
      label: (json['label'] as String?) ?? 'Standard',
      multiplier: (json['multiplier'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// Material option selectable in the scrap valuation dropdown.
///
/// [ratePerKg] remains `null` unless a verified backend pricing source supplies it.
class ValuationMaterialOption {
  final String id;
  final String name;
  final String categoryId;
  final bool recyclable;
  final double? ratePerKg;
  final String currency;
  final String unit;
  final String? grade;
  final String? rateType;
  final String? pricingSource;
  final DateTime? effectiveAt;
  final DateTime? expiresAt;
  final bool expiredRateHidden;
  final DateTime? lastUpdated;
  final List<QualityConditionOption> qualityOptions;

  const ValuationMaterialOption({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.recyclable,
    this.ratePerKg,
    this.currency = 'INR',
    this.unit = 'kg',
    this.grade,
    this.rateType,
    this.pricingSource,
    this.effectiveAt,
    this.expiresAt,
    this.expiredRateHidden = false,
    this.lastUpdated,
    this.qualityOptions = const [],
  });

  bool get hasRate => ratePerKg != null;
  bool get hasQualityOptions => qualityOptions.isNotEmpty;

  factory ValuationMaterialOption.fromCategory(WasteCategoryInfo category) {
    return ValuationMaterialOption(
      id: category.id,
      name: category.name,
      categoryId: category.id,
      recyclable: category.recyclable,
    );
  }

  factory ValuationMaterialOption.fromJson(Map<String, dynamic> json) {
    final rawQualities = json['quality_multipliers'];
    final List<QualityConditionOption> parsedQualities = rawQualities is List
        ? rawQualities
            .whereType<Map<String, dynamic>>()
            .map(QualityConditionOption.fromJson)
            .toList()
        : const [];

    final String? updatedStr = json['last_updated'] as String? ??
        json['updated_at'] as String?;
    final String? effectiveStr = json['effective_at'] as String?;
    final String? expiresStr = json['expires_at'] as String?;

    return ValuationMaterialOption(
      id: (json['id'] as String?) ??
          (json['material_id'] as String?) ??
          'unknown',
      name: (json['name'] as String?) ??
          (json['material_name'] as String?) ??
          'Unknown Material',
      categoryId: (json['category_id'] as String?) ??
          (json['id'] as String?) ??
          'unknown',
      recyclable: (json['recyclable'] as bool?) ?? true,
      ratePerKg: (json['rate_per_kg'] as num?)?.toDouble(),
      currency: (json['currency'] as String?) ?? 'INR',
      unit: (json['unit'] as String?) ?? 'kg',
      grade: json['grade'] as String?,
      rateType: json['rate_type'] as String?,
      pricingSource: json['pricing_source'] as String?,
      effectiveAt:
          effectiveStr != null ? DateTime.tryParse(effectiveStr) : null,
      expiresAt: expiresStr != null ? DateTime.tryParse(expiresStr) : null,
      expiredRateHidden: (json['expired_rate_hidden'] as bool?) ?? false,
      lastUpdated: updatedStr != null ? DateTime.tryParse(updatedStr) : null,
      qualityOptions: parsedQualities,
    );
  }
}

/// Verified valuation calculation output.
class ValuationEstimate {
  final String materialName;
  final double quantityKg;
  final double ratePerKg;
  final double estimatedTotal;
  final String currency;
  final String pricingSource;
  final String unit;
  final String? grade;
  final String rateType;
  final bool isIndicativeManual;
  final DateTime? lastUpdated;
  final String? qualityLabel;
  final double? qualityMultiplier;
  final double? grossMaterialValue;
  final double? qualityAdjustment;
  final double? contaminationDeduction;
  final double? totalExpenses;
  final double? estimatedNetReturn;
  final double? netReturnPerKg;
  final double? breakEvenSellingPrice;
  final double? breakEvenPerKg;
  final String? disclaimer;
  final bool isSampleDemo;

  const ValuationEstimate({
    required this.materialName,
    required this.quantityKg,
    required this.ratePerKg,
    required this.estimatedTotal,
    required this.currency,
    required this.pricingSource,
    this.unit = 'kg',
    this.grade,
    this.rateType = 'admin_verified',
    this.isIndicativeManual = false,
    this.lastUpdated,
    this.qualityLabel,
    this.qualityMultiplier,
    this.grossMaterialValue,
    this.qualityAdjustment,
    this.contaminationDeduction,
    this.totalExpenses,
    this.estimatedNetReturn,
    this.netReturnPerKg,
    this.breakEvenSellingPrice,
    this.breakEvenPerKg,
    this.disclaimer,
    this.isSampleDemo = false,
  });

  static double? _parseDecimalNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  /// Exact arithmetic calculation: Estimated Value = Quantity (kg) × Rate per kg (× quality multiplier if provided).
  static double computeTotal({
    required double quantityKg,
    required double ratePerKg,
    double qualityMultiplier = 1.0,
  }) {
    final raw = quantityKg * ratePerKg * qualityMultiplier;
    return double.parse(raw.toStringAsFixed(2));
  }

  factory ValuationEstimate.fromJson(Map<String, dynamic> json) {
    final materialName = (json['material_name'] as String?) ??
        (json['material'] as String?) ??
        '';
    final quantityKg = _parseDecimalNum(json['quantity_kg']);
    final ratePerKg = _parseDecimalNum(json['rate_per_kg']);
    final estimatedTotal = _parseDecimalNum(json['estimated_total']);

    if (materialName.trim().isEmpty ||
        quantityKg == null ||
        ratePerKg == null ||
        estimatedTotal == null) {
      throw const FormatException(
        'Missing required pricing fields in valuation response.',
      );
    }

    final updatedStr = (json['last_updated'] as String?) ??
        (json['updated_at'] as String?);

    return ValuationEstimate(
      materialName: materialName.trim(),
      quantityKg: quantityKg,
      ratePerKg: ratePerKg,
      estimatedTotal: estimatedTotal,
      currency: (json['currency'] as String?) ?? 'INR',
      unit: (json['unit'] as String?) ?? 'kg',
      grade: json['grade'] as String?,
      rateType: (json['rate_type'] as String?) ?? 'admin_verified',
      isIndicativeManual: (json['is_indicative_manual'] as bool?) ?? false,
      pricingSource:
          (json['pricing_source'] as String?) ?? 'KabadiSetu Backend Pricing',
      lastUpdated: updatedStr != null ? DateTime.tryParse(updatedStr) : null,
      qualityLabel: json['quality_label'] as String?,
      qualityMultiplier: _parseDecimalNum(json['quality_multiplier']),
      grossMaterialValue: _parseDecimalNum(json['gross_material_value']),
      qualityAdjustment: _parseDecimalNum(json['quality_adjustment']),
      contaminationDeduction:
          _parseDecimalNum(json['contamination_deduction']),
      totalExpenses: _parseDecimalNum(json['total_expenses']),
      estimatedNetReturn: _parseDecimalNum(json['estimated_net_return']),
      netReturnPerKg: _parseDecimalNum(json['net_return_per_kg']),
      breakEvenSellingPrice:
          _parseDecimalNum(json['break_even_selling_price']),
      breakEvenPerKg: _parseDecimalNum(json['break_even_per_kg']),
      disclaimer: json['disclaimer'] as String?,
    );
  }
}

/// Optional detailed expenses & manual rate request parameters for Phase 6 valuation.
class ValuationCalculationRequest {
  final ValuationMaterialOption material;
  final double quantityKg;
  final String unit;
  final String? grade;
  final QualityConditionOption? quality;
  final String? city;
  final double? manualRatePerKg;
  final double contaminationDeductionPct;
  final double contaminationDeductionInr;
  final double transportCost;
  final double laborCost;
  final double handlingSortingCost;
  final double platformCharge;
  final double otherExpenses;

  const ValuationCalculationRequest({
    required this.material,
    required this.quantityKg,
    this.unit = 'kg',
    this.grade,
    this.quality,
    this.city,
    this.manualRatePerKg,
    this.contaminationDeductionPct = 0.0,
    this.contaminationDeductionInr = 0.0,
    this.transportCost = 0.0,
    this.laborCost = 0.0,
    this.handlingSortingCost = 0.0,
    this.platformCharge = 0.0,
    this.otherExpenses = 0.0,
  });

  Map<String, dynamic> toJson() {
    return {
      'material_id': material.id,
      'quantity_kg': quantityKg,
      'unit': unit,
      if (grade != null && grade!.trim().isNotEmpty) 'grade': grade!.trim(),
      if (quality != null) 'quality_id': quality!.id,
      if (city != null && city!.trim().isNotEmpty) 'city': city!.trim(),
      if (manualRatePerKg != null)
        'manual_rate_per_kg': manualRatePerKg!.toStringAsFixed(2),
      'contamination_deduction_pct': contaminationDeductionPct.toStringAsFixed(2),
      'contamination_deduction_inr': contaminationDeductionInr.toStringAsFixed(2),
      'transport_cost': transportCost.toStringAsFixed(2),
      'labor_cost': laborCost.toStringAsFixed(2),
      'handling_sorting_cost': handlingSortingCost.toStringAsFixed(2),
      'platform_charge': platformCharge.toStringAsFixed(2),
      'other_expenses': otherExpenses.toStringAsFixed(2),
    };
  }
}

/// Catalog fetch wrapper indicating whether backend pricing is active.
class ValuationCatalogResponse {
  final List<ValuationMaterialOption> materials;
  final bool hasPricingConfigured;
  final String message;
  final String endpointUrl;

  const ValuationCatalogResponse({
    required this.materials,
    required this.hasPricingConfigured,
    required this.message,
    required this.endpointUrl,
  });
}

enum ValuationResponseStatus {
  success,
  pricingUnavailable,
  error,
}

/// Wrapper for valuation calculation responses.
class ValuationCalculationResponse {
  final ValuationResponseStatus status;
  final ValuationEstimate? estimate;
  final String message;
  final String? technicalDetail;
  final String endpointUrl;

  const ValuationCalculationResponse({
    required this.status,
    required this.message,
    required this.endpointUrl,
    this.estimate,
    this.technicalDetail,
  });

  bool get isSuccess =>
      status == ValuationResponseStatus.success && estimate != null;

  bool get isPricingUnavailable =>
      status == ValuationResponseStatus.pricingUnavailable;
}
