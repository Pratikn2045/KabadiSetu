import 'package:flutter/foundation.dart';
import '../models/valuation_models.dart';
import '../services/valuation_service.dart';

/// Lifecycle states for the Scrap Valuation screen.
enum ValuationStage {
  loadingCatalog,
  ready,
  calculating,
  result,
  pricingUnavailable,
  error,
}

/// Manages material selection, quantity validation, backend rate loading,
/// and calculation state separately from UI widgets.
class ValuationController extends ChangeNotifier {
  static const double maxQuantityKg = 10000.0;

  final ValuationClient _client;

  ValuationController({ValuationClient? client})
      : _client = client ?? ValuationService();

  ValuationStage _stage = ValuationStage.loadingCatalog;
  List<ValuationMaterialOption> _materials = const [];
  ValuationMaterialOption? _selectedMaterial;
  QualityConditionOption? _selectedQuality;
  String _quantityInput = '';
  String _unit = 'kg';
  String _grade = '';
  String _city = '';
  String _manualRateInput = '';
  String _contaminationPctInput = '';
  String _transportCostInput = '';
  String _laborCostInput = '';
  String _handlingCostInput = '';
  String _platformChargeInput = '';
  String _otherExpensesInput = '';
  String? _quantityError;
  String? _materialError;
  String? _errorMessage;
  String? _unavailableMessage;
  String? _technicalDetail;
  ValuationEstimate? _estimate;
  bool _hasPricingConfigured = false;

  ValuationStage get stage => _stage;
  List<ValuationMaterialOption> get materials => _materials;
  ValuationMaterialOption? get selectedMaterial => _selectedMaterial;
  QualityConditionOption? get selectedQuality => _selectedQuality;
  String get quantityInput => _quantityInput;
  String get unit => _unit;
  String get grade => _grade;
  String get city => _city;
  String get manualRateInput => _manualRateInput;
  String get contaminationPctInput => _contaminationPctInput;
  String get transportCostInput => _transportCostInput;
  String get laborCostInput => _laborCostInput;
  String get handlingCostInput => _handlingCostInput;
  String get platformChargeInput => _platformChargeInput;
  String get otherExpensesInput => _otherExpensesInput;
  String? get quantityError => _quantityError;
  String? get materialError => _materialError;
  String? get errorMessage => _errorMessage;
  String? get unavailableMessage => _unavailableMessage;
  String? get technicalDetail => _technicalDetail;
  ValuationEstimate? get estimate => _estimate;
  bool get hasPricingConfigured => _hasPricingConfigured;
  bool get isCalculating => _stage == ValuationStage.calculating;
  bool get isLoadingCatalog => _stage == ValuationStage.loadingCatalog;
  bool get showQualitySelector => _selectedMaterial?.hasQualityOptions ?? false;
  String get backendBaseUrl => _client.baseUrl;

  /// Loads available waste categories and backend rates if configured.
  Future<void> loadCatalog({
    String? initialCategory,
    String? initialMaterial,
  }) async {
    _stage = ValuationStage.loadingCatalog;
    _errorMessage = null;
    notifyListeners();

    try {
      final catalog = await _client.fetchMaterialsAndRates();
      _materials = catalog.materials;
      _hasPricingConfigured = catalog.hasPricingConfigured;

      if (_materials.isNotEmpty) {
        _selectedMaterial = _matchInitialMaterial(
              initialCategory: initialCategory,
              initialMaterial: initialMaterial,
            ) ??
            _materials.first;
        _selectedQuality = _selectedMaterial!.hasQualityOptions
            ? _selectedMaterial!.qualityOptions.first
            : null;
      }

      _stage = ValuationStage.ready;
    } catch (e) {
      _stage = ValuationStage.error;
      _errorMessage = 'Failed to load waste categories: $e';
    }
    notifyListeners();
  }

  ValuationMaterialOption? _matchInitialMaterial({
    String? initialCategory,
    String? initialMaterial,
  }) {
    final candidates = [initialCategory, initialMaterial]
        .whereType<String>()
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toList();
    if (candidates.isEmpty) return null;

    String normalizeToken(String raw) {
      if (raw.contains('e-waste') ||
          raw.contains('ewaste') ||
          raw.contains('electronic')) {
        return 'ewaste';
      }
      if (raw.contains('metal') ||
          raw.contains('iron') ||
          raw.contains('copper') ||
          raw.contains('alum')) {
        return 'metal';
      }
      if (raw.contains('paper') || raw.contains('cardboard')) {
        return 'paper';
      }
      if (raw.contains('organic') || raw.contains('biodegradable')) {
        return 'organic';
      }
      if (raw.contains('glass')) return 'glass';
      if (raw.contains('plastic')) return 'plastic';
      return raw;
    }

    for (final raw in candidates) {
      for (final option in _materials) {
        if (option.id.toLowerCase() == raw ||
            option.categoryId.toLowerCase() == raw ||
            option.name.toLowerCase() == raw ||
            option.name.toLowerCase().contains(raw)) {
          return option;
        }
      }
    }

    final normalizedTargets = candidates.map(normalizeToken).toSet();
    for (final option in _materials) {
      if (normalizedTargets.contains(normalizeToken(option.categoryId.toLowerCase())) ||
          normalizedTargets.contains(normalizeToken(option.name.toLowerCase()))) {
        return option;
      }
    }
    return null;
  }

  void selectMaterial(ValuationMaterialOption? material) {
    _selectedMaterial = material;
    _materialError = null;
    _selectedQuality = (material != null && material.hasQualityOptions)
        ? material.qualityOptions.first
        : null;
    if (_stage == ValuationStage.result ||
        _stage == ValuationStage.pricingUnavailable ||
        _stage == ValuationStage.error) {
      _stage = ValuationStage.ready;
    }
    notifyListeners();
  }

  void selectQuality(QualityConditionOption? quality) {
    _selectedQuality = quality;
    notifyListeners();
  }

  void updateQuantity(String value) {
    _quantityInput = value;
    if (_quantityError != null) {
      _quantityError = validateQuantityText(value);
      notifyListeners();
    }
  }

  void updateUnit(String value) {
    _unit = (value == 'ton') ? 'ton' : 'kg';
    notifyListeners();
  }

  void updateGrade(String value) => _grade = value;
  void updateCity(String value) => _city = value;
  void updateManualRate(String value) => _manualRateInput = value;
  void updateContaminationPct(String value) => _contaminationPctInput = value;
  void updateTransportCost(String value) => _transportCostInput = value;
  void updateLaborCost(String value) => _laborCostInput = value;
  void updateHandlingCost(String value) => _handlingCostInput = value;
  void updatePlatformCharge(String value) => _platformChargeInput = value;
  void updateOtherExpenses(String value) => _otherExpensesInput = value;

  static double _parseNonNegative(String raw) {
    final parsed = double.tryParse(raw.trim());
    if (parsed == null || !parsed.isFinite || parsed < 0) return 0.0;
    return parsed;
  }

  static double? _parsePositiveNullable(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
    return parsed;
  }

  /// Validates user weight input in kilograms and returns an error string if invalid.
  static String? validateQuantityText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Please enter quantity in kilograms.';
    }

    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      return 'Enter a valid numeric weight (e.g., 2.5).';
    }

    if (parsed <= 0) {
      return 'Quantity must be greater than 0 kg.';
    }

    if (parsed > maxQuantityKg) {
      return 'Quantity cannot exceed 10,000 kg per calculation.';
    }

    return null;
  }

  Future<void> calculateValue() async {
    if (_stage == ValuationStage.calculating) return;

    _materialError =
        _selectedMaterial == null ? 'Please select a material category.' : null;
    _quantityError = validateQuantityText(_quantityInput);

    if (_materialError != null || _quantityError != null) {
      notifyListeners();
      return;
    }

    final parsedQty = double.parse(_quantityInput.trim());

    _stage = ValuationStage.calculating;
    _errorMessage = null;
    _unavailableMessage = null;
    _technicalDetail = null;
    notifyListeners();

    final client = _client;
    final ValuationCalculationResponse response;
    if (client is DetailedValuationClient) {
      response = await client.calculateDetailedValuation(
        ValuationCalculationRequest(
          material: _selectedMaterial!,
          quantityKg: parsedQty,
          unit: _unit,
          grade: _grade.trim().isEmpty ? null : _grade.trim(),
          quality: _selectedQuality,
          city: _city.trim().isEmpty ? null : _city.trim(),
          manualRatePerKg: _parsePositiveNullable(_manualRateInput),
          contaminationDeductionPct:
              _parseNonNegative(_contaminationPctInput).clamp(0.0, 90.0),
          transportCost: _parseNonNegative(_transportCostInput),
          laborCost: _parseNonNegative(_laborCostInput),
          handlingSortingCost: _parseNonNegative(_handlingCostInput),
          platformCharge: _parseNonNegative(_platformChargeInput),
          otherExpenses: _parseNonNegative(_otherExpensesInput),
        ),
      );
    } else {
      response = await client.calculateValuation(
        material: _selectedMaterial!,
        quantityKg: parsedQty,
        quality: _selectedQuality,
      );
    }

    if (response.isSuccess && response.estimate != null) {
      _estimate = response.estimate;
      _stage = ValuationStage.result;
      notifyListeners();
      return;
    }

    if (response.isPricingUnavailable) {
      _estimate = null;
      _unavailableMessage = response.message;
      _technicalDetail = response.technicalDetail;
      _stage = ValuationStage.pricingUnavailable;
      notifyListeners();
      return;
    }

    _estimate = null;
    _errorMessage = response.message;
    _technicalDetail = response.technicalDetail;
    _stage = ValuationStage.error;
    notifyListeners();
  }

  /// Resets all inputs and calculated output cleanly.
  void clearAll() {
    _quantityInput = '';
    _unit = 'kg';
    _grade = '';
    _city = '';
    _manualRateInput = '';
    _contaminationPctInput = '';
    _transportCostInput = '';
    _laborCostInput = '';
    _handlingCostInput = '';
    _platformChargeInput = '';
    _otherExpensesInput = '';
    _quantityError = null;
    _materialError = null;
    _errorMessage = null;
    _unavailableMessage = null;
    _technicalDetail = null;
    _estimate = null;
    if (_materials.isNotEmpty) {
      _selectedMaterial = _materials.first;
      _selectedQuality = _selectedMaterial!.hasQualityOptions
          ? _selectedMaterial!.qualityOptions.first
          : null;
    }
    _stage = ValuationStage.ready;
    notifyListeners();
  }

  /// Clears previous result while keeping the form ready for another calculation.
  void calculateAnother() {
    _estimate = null;
    _quantityInput = '';
    _quantityError = null;
    _errorMessage = null;
    _unavailableMessage = null;
    _technicalDetail = null;
    _stage = ValuationStage.ready;
    notifyListeners();
  }

  /// Explicitly computes an illustrative demo calculation ONLY when requested
  /// by the user while backend pricing is unavailable. Never called automatically.
  void calculateSampleDemoEstimate() {
    final material = _selectedMaterial;
    if (material == null) return;

    final err = validateQuantityText(_quantityInput);
    if (err != null) {
      _quantityError = err;
      notifyListeners();
      return;
    }

    final parsedQty = double.parse(_quantityInput.trim());
    const Map<String, double> illustrativeRates = {
      'plastic': 18.0,
      'paper': 12.0,
      'glass': 4.0,
      'metal': 45.0,
      'ewaste': 35.0,
      'organic': 0.0,
    };

    final double demoRate =
        illustrativeRates[material.categoryId.toLowerCase()] ?? 15.0;
    final double total = ValuationEstimate.computeTotal(
      quantityKg: parsedQty,
      ratePerKg: demoRate,
    );

    _estimate = ValuationEstimate(
      materialName: material.name,
      quantityKg: parsedQty,
      ratePerKg: demoRate,
      estimatedTotal: total,
      currency: 'INR',
      pricingSource: 'Sample Reference Rates (Demo Only — Not Live Market Data)',
      isSampleDemo: true,
    );
    _stage = ValuationStage.result;
    notifyListeners();
  }
}
