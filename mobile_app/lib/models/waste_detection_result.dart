/// Typed models for KabadiSetu waste categories, YOLOv8 status, and detections.
///
/// Maps directly to backend schemas in `backend/app/schemas/vision.py` and
/// `backend/app/api/v1/endpoints/waste.py` without fabricating predictions.
class WasteCategoryInfo {
  final String id;
  final String name;
  final bool recyclable;

  const WasteCategoryInfo({
    required this.id,
    required this.name,
    required this.recyclable,
  });

  factory WasteCategoryInfo.fromJson(Map<String, dynamic> json) {
    return WasteCategoryInfo(
      id: (json['id'] as String?) ?? 'unknown',
      name: (json['name'] as String?) ?? 'Unknown',
      recyclable: (json['recyclable'] as bool?) ?? false,
    );
  }

  /// Canonical categories documented by `GET /api/v1/waste/categories`.
  static const List<WasteCategoryInfo> supportedCategories = [
    WasteCategoryInfo(id: 'plastic', name: 'Plastic', recyclable: true),
    WasteCategoryInfo(id: 'paper', name: 'Paper & Cardboard', recyclable: true),
    WasteCategoryInfo(id: 'glass', name: 'Glass', recyclable: true),
    WasteCategoryInfo(
      id: 'metal',
      name: 'Metals (Iron, Copper, Aluminum)',
      recyclable: true,
    ),
    WasteCategoryInfo(id: 'ewaste', name: 'Electronic Waste', recyclable: true),
    WasteCategoryInfo(
      id: 'organic',
      name: 'Organic / Biodegradable',
      recyclable: false,
    ),
  ];
}

/// Availability status returned by `GET /api/v1/vision/status`.
class VisionModelStatus {
  final bool configured;
  final bool weightsPresent;
  final bool runtimeAvailable;
  final String modelPath;
  final String modelName;
  final List<String> expectedClasses;
  final String message;

  const VisionModelStatus({
    required this.configured,
    required this.weightsPresent,
    required this.runtimeAvailable,
    required this.modelPath,
    required this.modelName,
    required this.expectedClasses,
    required this.message,
  });

  factory VisionModelStatus.fromJson(Map<String, dynamic> json) {
    final rawClasses = json['expected_classes'];
    final classes = rawClasses is List
        ? rawClasses.map((e) => e.toString()).toList()
        : const <String>[];

    return VisionModelStatus(
      configured: (json['configured'] as bool?) ?? false,
      weightsPresent: (json['weights_present'] as bool?) ?? false,
      runtimeAvailable: (json['runtime_available'] as bool?) ?? false,
      modelPath: (json['model_path'] as String?) ?? 'ai_vision/models/best.pt',
      modelName: (json['model_name'] as String?) ?? 'best.pt',
      expectedClasses: classes,
      message: (json['message'] as String?) ?? 'AI model status unknown.',
    );
  }
}

/// Pixel bounding box coordinates [x1, y1, x2, y2] returned by YOLOv8.
class DetectionBoundingBox {
  final double x1;
  final double y1;
  final double x2;
  final double y2;

  const DetectionBoundingBox({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });

  factory DetectionBoundingBox.fromJson(Map<String, dynamic> json) {
    final x1 = (json['x1'] as num?)?.toDouble();
    final y1 = (json['y1'] as num?)?.toDouble();
    final x2 = (json['x2'] as num?)?.toDouble();
    final y2 = (json['y2'] as num?)?.toDouble();

    if (x1 == null || y1 == null || x2 == null || y2 == null) {
      throw const FormatException('Invalid bounding box coordinates.');
    }

    return DetectionBoundingBox(x1: x1, y1: y1, x2: x2, y2: y2);
  }

  double get width => (x2 - x1).abs();
  double get height => (y2 - y1).abs();
}

/// Single object detected by YOLOv8 inference.
class DetectedWasteObject {
  final int classId;
  final String className;
  final double confidence;
  final DetectionBoundingBox? bbox;

  const DetectedWasteObject({
    required this.classId,
    required this.className,
    required this.confidence,
    this.bbox,
  });

  factory DetectedWasteObject.fromJson(Map<String, dynamic> json) {
    final rawClassName = json['class_name'];
    final rawConfidence = (json['confidence'] as num?)?.toDouble();
    if (rawClassName is! String ||
        rawClassName.trim().isEmpty ||
        rawConfidence == null) {
      throw const FormatException(
        'Detection item missing class_name or confidence.',
      );
    }

    final normalizedConfidence =
        (rawConfidence > 1.0 ? rawConfidence / 100.0 : rawConfidence)
            .clamp(0.0, 1.0);

    final rawBbox = json['bbox'];
    final DetectionBoundingBox? parsedBbox = rawBbox is Map<String, dynamic>
        ? DetectionBoundingBox.fromJson(rawBbox)
        : null;

    return DetectedWasteObject(
      classId: (json['class_id'] as num?)?.toInt() ?? 0,
      className: rawClassName.trim(),
      confidence: normalizedConfidence,
      bbox: parsedBbox,
    );
  }

  String get displayLabel => WasteDetectionResult.formatCategoryName(className);
  String get formattedConfidence => '${(confidence * 100).toStringAsFixed(1)}%';
}

/// Complete prediction response from `POST /api/v1/vision/detect`.
class WasteDetectionResult {
  final String detectedMaterial;
  final String categoryId;
  final String categoryName;
  final double? confidence;
  final List<DetectedWasteObject> detections;
  final int? imageWidth;
  final int? imageHeight;
  final bool? isRecyclable;
  final String? materialDescription;
  final List<String> recyclingGuidance;
  final String? estimatedValueDisplay;
  final String? modelVersion;
  final List<String> modelClasses;
  final String confidenceTier;
  final String recognitionStatus;
  final bool requiresManualConfirmation;
  final String? qualityObservation;
  final String quantityDisclaimer;
  final String? scanId;

  const WasteDetectionResult({
    required this.detectedMaterial,
    required this.categoryId,
    required this.categoryName,
    this.confidence,
    this.detections = const [],
    this.imageWidth,
    this.imageHeight,
    this.isRecyclable,
    this.materialDescription,
    this.recyclingGuidance = const [],
    this.estimatedValueDisplay,
    this.modelVersion,
    this.modelClasses = const [],
    this.confidenceTier = 'none',
    this.recognitionStatus = 'manual_confirmation_required',
    this.requiresManualConfirmation = true,
    this.qualityObservation,
    this.quantityDisclaimer =
        'Visual inference identifies detected objects only; physical weighing is required for settlement.',
    this.scanId,
  });

  bool get hasDetections => detections.isNotEmpty || detectedMaterial != 'No Waste Detected';
  int get detectionCount => detections.length;

  /// Parses `VisionDetectResponse` JSON from `POST /api/v1/vision/detect`.
  factory WasteDetectionResult.fromJson(Map<String, dynamic> json) {
    // 1. Standard YOLOv8 schema: {success, model, detections: [...], image_width, image_height}
    if (json.containsKey('detections')) {
      final rawDetections = json['detections'];
      if (rawDetections is! List) {
        throw const FormatException('Expected detections to be a list.');
      }

      final detections = rawDetections
          .whereType<Map<String, dynamic>>()
          .map(DetectedWasteObject.fromJson)
          .toList()
        ..sort((a, b) => b.confidence.compareTo(a.confidence));

      if (rawDetections.isNotEmpty && detections.isEmpty) {
        throw const FormatException('Malformed detection entries in response.');
      }

      final int? width = (json['image_width'] as num?)?.toInt();
      final int? height = (json['image_height'] as num?)?.toInt();
      final String? modelName = _nonEmptyString(json['model']) ??
          _nonEmptyString(json['model_version']);
      final rawClasses = json['model_classes'];
      final List<String> modelClasses = rawClasses is List
          ? rawClasses.map((e) => e.toString()).toList()
          : const <String>[];
      final String confidenceTier = _nonEmptyString(json['confidence_tier']) ??
          (detections.isEmpty
              ? 'none'
              : (detections.first.confidence >= 0.70 ? 'high' : 'low'));
      final String recognitionStatus = _nonEmptyString(json['recognition_status']) ??
          (detections.isEmpty
              ? 'unknown_unconfirmed'
              : (confidenceTier == 'high'
                  ? 'ai_suggested'
                  : 'manual_confirmation_required'));
      final bool requiresManualConfirmation =
          (json['requires_manual_confirmation'] as bool?) ??
              (recognitionStatus != 'ai_suggested');
      final String? qualityObservation =
          _nonEmptyString(json['quality_observation']);
      final String quantityDisclaimer =
          _nonEmptyString(json['quantity_disclaimer']) ??
              'Visual inference identifies detected objects only; physical weighing is required for settlement.';

      final String? scanId = _nonEmptyString(json['scan_id']);

      if (detections.isEmpty) {
        return WasteDetectionResult(
          detectedMaterial: 'No Waste Detected',
          categoryId: 'none',
          categoryName: 'No Detections',
          confidence: null,
          detections: const [],
          imageWidth: width,
          imageHeight: height,
          modelVersion: modelName,
          modelClasses: modelClasses,
          confidenceTier: 'none',
          recognitionStatus: recognitionStatus,
          requiresManualConfirmation: true,
          qualityObservation: qualityObservation,
          quantityDisclaimer: quantityDisclaimer,
          scanId: scanId,
        );
      }

      final top = detections.first;
      return WasteDetectionResult(
        detectedMaterial: top.displayLabel,
        categoryId: top.className.toLowerCase(),
        categoryName: top.displayLabel,
        confidence: top.confidence,
        detections: detections,
        imageWidth: width,
        imageHeight: height,
        modelVersion: modelName,
        modelClasses: modelClasses,
        confidenceTier: confidenceTier,
        recognitionStatus: recognitionStatus,
        requiresManualConfirmation: requiresManualConfirmation,
        qualityObservation: qualityObservation,
        quantityDisclaimer: quantityDisclaimer,
        scanId: scanId,
      );
    }

    // 2. Legacy/compatible single-object JSON payload fallback
    final String? material = _nonEmptyString(
      json['detected_material'] ?? json['material'] ?? json['label'],
    );
    final String? rawCategoryId = _nonEmptyString(
      json['category_id'] ?? json['category'],
    );
    final String? rawCategoryName = _nonEmptyString(json['category_name']);

    if (material == null && rawCategoryId == null && rawCategoryName == null) {
      throw const FormatException(
        'Missing required detections, material, or category field in response.',
      );
    }

    final rawConfidence = (json['confidence'] as num?)?.toDouble();
    final double? normalizedConfidence = rawConfidence == null
        ? null
        : (rawConfidence > 1.0 ? rawConfidence / 100.0 : rawConfidence)
            .clamp(0.0, 1.0);

    final bool? recyclable = json['is_recyclable'] is bool
        ? json['is_recyclable'] as bool
        : (json['recyclable'] is bool ? json['recyclable'] as bool : null);

    final String? description = _nonEmptyString(
      json['description'] ?? json['material_description'],
    );

    final dynamic rawGuidance =
        json['disposal_instructions'] ?? json['recycling_guidance'];
    final List<String> guidance = rawGuidance is List
        ? rawGuidance
            .map((item) => item.toString().trim())
            .where((text) => text.isNotEmpty)
            .toList()
        : const [];

    String? estimatedValueDisplay;
    final dynamic rawValueText = json['estimated_value_display'];
    final dynamic rawValueNum = json['estimated_value'];
    if (rawValueText is String && rawValueText.trim().isNotEmpty) {
      estimatedValueDisplay = rawValueText.trim();
    } else if (rawValueNum is num) {
      final currency = _nonEmptyString(json['currency']) ?? 'INR';
      final unit = _nonEmptyString(json['price_unit']) ?? 'kg';
      estimatedValueDisplay = '$currency ${rawValueNum.toStringAsFixed(2)} / $unit';
    }

    final resolvedCategoryId = rawCategoryId ?? 'unknown';
    final resolvedCategoryName =
        rawCategoryName ?? formatCategoryName(resolvedCategoryId);

    final singleDetection = normalizedConfidence != null
        ? [
            DetectedWasteObject(
              classId: 0,
              className: resolvedCategoryId,
              confidence: normalizedConfidence,
            ),
          ]
        : const <DetectedWasteObject>[];

    return WasteDetectionResult(
      detectedMaterial: material ?? resolvedCategoryName,
      categoryId: resolvedCategoryId,
      categoryName: resolvedCategoryName,
      confidence: normalizedConfidence,
      detections: singleDetection,
      isRecyclable: recyclable,
      materialDescription: description,
      recyclingGuidance: guidance,
      estimatedValueDisplay: estimatedValueDisplay,
      modelVersion: _nonEmptyString(json['model_version']),
    );
  }

  String get formattedConfidence {
    if (confidence == null) {
      return 'Not provided';
    }
    return '${(confidence! * 100).toStringAsFixed(1)}%';
  }

  static String? _nonEmptyString(dynamic value) {
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return null;
  }

  static String formatCategoryName(String id) {
    switch (id.toLowerCase()) {
      case 'plastic':
        return 'Plastic';
      case 'paper':
        return 'Paper & Cardboard';
      case 'glass':
        return 'Glass';
      case 'metal':
        return 'Metals';
      case 'ewaste':
        return 'Electronic Waste';
      case 'organic':
        return 'Organic / Biodegradable';
      default:
        return id.isEmpty
            ? 'Unclassified'
            : '${id[0].toUpperCase()}${id.substring(1)}';
    }
  }
}

/// Outcome states for a backend waste detection request.
enum WasteDetectionStatus {
  /// Backend returned a valid prediction payload (including 0 detections).
  success,

  /// Backend reached, but YOLOv8 weights/runtime are not configured (HTTP 503).
  modelNotConfigured,

  /// Request timed out (client TimeoutException or HTTP 504).
  timeout,

  /// Backend is unreachable, offline, or endpoint missing (404/network error).
  backendUnavailable,

  /// Server rejected image (400/413/415) or returned 500/invalid JSON.
  error,
}

/// Service response wrapper separating network/API outcomes from UI state.
class WasteDetectionResponse {
  final WasteDetectionStatus status;
  final WasteDetectionResult? result;
  final String message;
  final String? technicalDetail;
  final String? expectedWeightsPath;
  final String endpointUrl;

  const WasteDetectionResponse({
    required this.status,
    required this.message,
    required this.endpointUrl,
    this.result,
    this.technicalDetail,
    this.expectedWeightsPath,
  });

  bool get isSuccess => status == WasteDetectionStatus.success && result != null;
  bool get isModelNotConfigured =>
      status == WasteDetectionStatus.modelNotConfigured;
  bool get isBackendUnavailable =>
      status == WasteDetectionStatus.backendUnavailable ||
      status == WasteDetectionStatus.timeout;
}

/// Request payload for `POST /api/v1/vision/scans/{scan_id}/confirm`.
class VisionScanConfirmRequest {
  final String confirmedCategory;
  final String? materialGrade;
  final String? declaredQuality;
  final double? declaredWeightKg;
  final bool weightVerified;
  final String? correctionNotes;

  const VisionScanConfirmRequest({
    required this.confirmedCategory,
    this.materialGrade,
    this.declaredQuality,
    this.declaredWeightKg,
    this.weightVerified = false,
    this.correctionNotes,
  });

  Map<String, dynamic> toJson() {
    return {
      'confirmed_category': confirmedCategory.trim().toLowerCase(),
      if (materialGrade != null && materialGrade!.trim().isNotEmpty)
        'material_grade': materialGrade!.trim(),
      if (declaredQuality != null && declaredQuality!.trim().isNotEmpty)
        'declared_quality': declaredQuality!.trim(),
      if (declaredWeightKg != null)
        'declared_weight_kg': declaredWeightKg!.toStringAsFixed(3),
      'weight_verified': weightVerified,
      if (correctionNotes != null && correctionNotes!.trim().isNotEmpty)
        'correction_notes': correctionNotes!.trim(),
    };
  }
}

/// Persisted confirmation / correction response from backend `VisionScanOut`.
class VisionScanConfirmationResult {
  final String id;
  final String primaryCategory;
  final String? confirmedCategory;
  final String? materialGrade;
  final String? declaredQuality;
  final double? declaredWeightKg;
  final bool weightVerified;
  final bool isManuallyCorrected;
  final String recognitionStatus;
  final String? correctionNotes;
  final DateTime? confirmedAt;

  const VisionScanConfirmationResult({
    required this.id,
    required this.primaryCategory,
    this.confirmedCategory,
    this.materialGrade,
    this.declaredQuality,
    this.declaredWeightKg,
    this.weightVerified = false,
    this.isManuallyCorrected = false,
    this.recognitionStatus = 'user_confirmed',
    this.correctionNotes,
    this.confirmedAt,
  });

  static double? _parseNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  factory VisionScanConfirmationResult.fromJson(Map<String, dynamic> json) {
    final confirmedAtStr = json['confirmed_at'] as String?;
    return VisionScanConfirmationResult(
      id: (json['id'] as String?) ?? '',
      primaryCategory: (json['primary_category'] as String?) ?? 'unknown',
      confirmedCategory: json['confirmed_category'] as String?,
      materialGrade: json['material_grade'] as String?,
      declaredQuality: json['declared_quality'] as String?,
      declaredWeightKg: _parseNum(json['declared_weight_kg']),
      weightVerified: (json['weight_verified'] as bool?) ?? false,
      isManuallyCorrected: (json['is_manually_corrected'] as bool?) ?? false,
      recognitionStatus:
          (json['recognition_status'] as String?) ?? 'user_confirmed',
      correctionNotes: json['correction_notes'] as String?,
      confirmedAt:
          confirmedAtStr != null ? DateTime.tryParse(confirmedAtStr) : null,
    );
  }
}
