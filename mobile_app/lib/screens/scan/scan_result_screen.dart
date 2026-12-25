import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/waste_detection_result.dart';
import '../../services/auth_service.dart';
import '../../services/waste_detection_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../listings/waste_listings_screen.dart';
import '../negotiation/negotiation_screen.dart';
import '../valuation/valuation_screen.dart';
import 'widgets/detection_bounding_box_overlay.dart';

/// Displays verified YOLOv8 detection output with aspect-ratio-aligned bounding
/// boxes, multi-object selection, zero-detection state, human confirmation, and CTAs.
class ScanResultScreen extends StatefulWidget {
  final WasteDetectionResult result;
  final Uint8List? imageBytes;
  final VisionScanConfirmationClient? confirmationClient;

  const ScanResultScreen({
    super.key,
    required this.result,
    this.imageBytes,
    this.confirmationClient,
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  int _selectedIndex = 0;
  String? _overrideCategoryId;
  bool _explicitlyConfirmed = false;
  bool _showOverridePicker = false;
  bool _showConfirmDetailsForm = false;
  String _declaredQuality = 'clean';
  bool _weightVerified = false;
  bool _savingConfirmation = false;
  String? _confirmationMessage;
  String? _confirmationError;
  VisionScanConfirmationResult? _savedConfirmation;

  final TextEditingController _gradeController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  @override
  void dispose() {
    _gradeController.dispose();
    _weightController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ScanResultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != widget.result) {
      _selectedIndex = 0;
      _overrideCategoryId = null;
      _explicitlyConfirmed = false;
      _showOverridePicker = false;
      _savedConfirmation = null;
      _confirmationMessage = null;
      _confirmationError = null;
      _declaredQuality = 'clean';
      _weightVerified = false;
      _gradeController.clear();
      _weightController.clear();
      _notesController.clear();
    }
  }

  Future<void> _submitConfirmation(String activeCategoryId) async {
    final scanId = widget.result.scanId;
    final parsedWeight = _weightController.text.trim().isEmpty
        ? null
        : double.tryParse(_weightController.text.trim());
    if (_weightController.text.trim().isNotEmpty &&
        (parsedWeight == null || parsedWeight <= 0)) {
      setState(() {
        _confirmationError = 'Enter a valid positive weight in kg.';
      });
      return;
    }

    if (scanId == null || !AuthService.instance.isAuthenticated) {
      setState(() {
        _overrideCategoryId = activeCategoryId;
        _confirmationError = null;
        _confirmationMessage = scanId == null
            ? 'Material selection updated locally (no backend scan ID).'
            : 'Material selection updated locally. Sign in to persist scan confirmation to PostgreSQL.';
      });
      return;
    }

    setState(() {
      _savingConfirmation = true;
      _confirmationError = null;
      _confirmationMessage = null;
    });

    try {
      final client = widget.confirmationClient ?? WasteDetectionService();
      final saved = await client.confirmVisionScan(
        scanId: scanId,
        request: VisionScanConfirmRequest(
          confirmedCategory: activeCategoryId,
          materialGrade: _gradeController.text.trim().isEmpty
              ? null
              : _gradeController.text.trim(),
          declaredQuality: _declaredQuality,
          declaredWeightKg: parsedWeight,
          weightVerified: _weightVerified,
          correctionNotes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
        ),
      );
      if (!mounted) return;
      setState(() {
        _savedConfirmation = saved;
        _overrideCategoryId = saved.confirmedCategory ?? activeCategoryId;
        _explicitlyConfirmed = true;
        _savingConfirmation = false;
        _confirmationMessage = saved.isManuallyCorrected
            ? 'Manual correction saved (${saved.confirmedCategory}) — AI original prediction preserved.'
            : 'AI classification confirmed (${saved.confirmedCategory}).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingConfirmation = false;
        _confirmationError = e.toString();
      });
    }
  }

  String get _aiMaterialName {
    final detections = widget.result.detections;
    final selectedDetection =
        detections.isNotEmpty && _selectedIndex < detections.length
        ? detections[_selectedIndex]
        : null;
    return selectedDetection?.displayLabel ?? widget.result.detectedMaterial;
  }

  String get _aiCategoryId {
    final detections = widget.result.detections;
    final selectedDetection =
        detections.isNotEmpty && _selectedIndex < detections.length
        ? detections[_selectedIndex]
        : null;
    return selectedDetection?.className.toLowerCase() ??
        widget.result.categoryId;
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final hasDetections = result.hasDetections;
    final detections = result.detections;
    final DetectedWasteObject? selectedDetection =
        detections.isNotEmpty && _selectedIndex < detections.length
        ? detections[_selectedIndex]
        : null;

    final String aiMaterialName = _aiMaterialName;
    final String aiCategoryId = _aiCategoryId;
    final String activeCategoryId = _overrideCategoryId ?? aiCategoryId;
    final String activeMaterialName = _overrideCategoryId != null
        ? WasteDetectionResult.formatCategoryName(_overrideCategoryId!)
        : aiMaterialName;
    final double? activeConfidence =
        selectedDetection?.confidence ?? result.confidence;
    final String activeConfidenceText =
        selectedDetection?.formattedConfidence ?? result.formattedConfidence;
    final bool hasLowConfidence =
        activeConfidence == null ||
        activeConfidence < 0.70 ||
        result.confidenceTier.toLowerCase() == 'low';
    final bool backendFlaggedUncertain =
        result.recognitionStatus == 'manual_confirmation_required' &&
        result.confidenceTier.toLowerCase() != 'none';
    final bool isUncertainPrediction =
        !hasDetections || hasLowConfidence || backendFlaggedUncertain;
    final bool isMaterialConfirmed =
        _explicitlyConfirmed ||
        _overrideCategoryId != null ||
        _savedConfirmation != null ||
        (hasDetections && !isUncertainPrediction);
    final bool? activeIsRecyclable = _overrideCategoryId != null
        ? WasteCategoryInfo.supportedCategories
              .firstWhere(
                (c) => c.id == _overrideCategoryId,
                orElse: () => const WasteCategoryInfo(
                  id: 'unknown',
                  name: 'Unknown',
                  recyclable: true,
                ),
              )
              .recyclable
        : result.isRecyclable;

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Detection Results')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: ResponsivePageContainer(
            desktopMaxWidth: 1280,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStatusBanner(hasDetections),
                const SizedBox(height: 16),
                ResponsiveSplitView(
                  primaryFlex: 5,
                  secondaryFlex: 5,
                  splitMinWidth: 900,
                  gap: 20,
                  primary: widget.imageBytes != null
                      ? AppCard(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Uploaded Image',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: AppTypography.of(
                                          context,
                                        ).cardHeading,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: hasDetections
                                          ? AppColors.secondaryLight
                                          : AppColors.surfaceVariant,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      'Detected Objects: ${result.detectionCount}',
                                      style: TextStyle(
                                        fontSize: AppTypography.of(
                                          context,
                                        ).statusChip,
                                        fontWeight: FontWeight.bold,
                                        color: hasDetections
                                            ? AppColors.primary
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              DetectionBoundingBoxOverlay(
                                imageBytes: widget.imageBytes!,
                                detections: detections,
                                selectedIndex: _selectedIndex,
                                imageWidth: result.imageWidth,
                                imageHeight: result.imageHeight,
                                onSelectDetection: (idx) {
                                  setState(() {
                                    _selectedIndex = idx;
                                    _overrideCategoryId = null;
                                    _explicitlyConfirmed = false;
                                  });
                                },
                              ),
                              if (detections.length > 1) ...[
                                const SizedBox(height: 8),
                                Text(
                                  'Tip: Tap a bounding box or list item below to inspect its coordinates and score.',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(context).caption,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )
                      : const AppCard(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'No image preview available for this scan.',
                          ),
                        ),
                  secondary: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!hasDetections) ...[
                        _buildNoDetectionCard(),
                        const SizedBox(height: 16),
                        _buildMaterialConfirmationCard(
                          hasDetections: false,
                          activeCategoryId: activeCategoryId,
                          aiMaterialName: aiMaterialName,
                        ),
                      ] else ...[
                        _buildSelectedDetectionCard(
                          materialName: activeMaterialName,
                          aiMaterialName: aiMaterialName,
                          aiCategoryId: aiCategoryId,
                          activeCategoryId: activeCategoryId,
                          isOverridden:
                              _overrideCategoryId != null &&
                              _overrideCategoryId != aiCategoryId,
                          isRecyclable: activeIsRecyclable,
                          confidence: activeConfidence,
                          confidenceText: activeConfidenceText,
                          selectedDetection: selectedDetection,
                        ),
                        if (detections.length > 1) ...[
                          const SizedBox(height: 16),
                          _buildAllDetectionsList(detections),
                        ],
                        if (result.materialDescription != null) ...[
                          const SizedBox(height: 16),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Material Description',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).cardHeading,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  result.materialDescription!,
                                  style: TextStyle(
                                    fontSize: AppTypography.of(context).body,
                                    color: AppColors.textSecondary,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (result.estimatedValueDisplay != null) ...[
                          const SizedBox(height: 16),
                          AppCard(
                            backgroundColor: AppColors.secondaryLight,
                            borderSide: const BorderSide(
                              color: AppColors.accent,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.currency_rupee_rounded,
                                  color: AppColors.primary,
                                  size: 24,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Estimated Value',
                                        style: TextStyle(
                                          fontSize: AppTypography.of(
                                            context,
                                          ).secondary,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        result.estimatedValueDisplay!,
                                        style: TextStyle(
                                          fontSize: AppTypography.of(
                                            context,
                                          ).cardHeading,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (result.recyclingGuidance.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _buildGuidanceCard(result.recyclingGuidance),
                        ],
                      ],
                      const SizedBox(height: 16),
                      _buildVerificationDetailsCard(activeCategoryId),
                      if (hasDetections &&
                          isUncertainPrediction &&
                          !isMaterialConfirmed) ...[
                        const SizedBox(height: 16),
                        _buildMaterialConfirmationCard(
                          hasDetections: true,
                          activeCategoryId: activeCategoryId,
                          aiMaterialName: aiMaterialName,
                          confidenceText: activeConfidenceText,
                        ),
                      ],
                      const SizedBox(height: 20),
                      if (isMaterialConfirmed) ...[
                        AppButton(
                          text: 'Confirm Material & Estimate Value',
                          icon: Icons.calculate_outlined,
                          onPressed: () {
                            final enteredWeight = double.tryParse(
                              _weightController.text.trim(),
                            );
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ValuationScreen(
                                  initialCategory: activeCategoryId,
                                  initialMaterial: activeMaterialName,
                                  initialQuantityKg: enteredWeight,
                                  scanId: result.scanId,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        AppButton(
                          text: 'Compare Offers & Net Return',
                          icon: Icons.trending_up_rounded,
                          type: AppButtonType.outlined,
                          onPressed: () {
                            final enteredWeight = double.tryParse(
                              _weightController.text.trim(),
                            );
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => NegotiationScreen(
                                  initialCategory: activeCategoryId,
                                  initialQuantityKg: enteredWeight,
                                  initialGrade:
                                      _gradeController.text.trim().isEmpty
                                      ? null
                                      : _gradeController.text.trim(),
                                  initialQuality: _declaredQuality,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        AppButton(
                          text: 'Post Scrap from Scan',
                          icon: Icons.inventory_2_outlined,
                          type: AppButtonType.outlined,
                          onPressed: () {
                            final enteredWeight = double.tryParse(
                              _weightController.text.trim(),
                            );
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => WasteListingsScreen(
                                  prefillTitle: '$activeMaterialName Bundle',
                                  prefillCategory: activeMaterialName,
                                  prefillWeightKg: enteredWeight,
                                  prefillScanId: result.scanId,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                      AppButton(
                        text: 'Scan Another Item',
                        icon: Icons.qr_code_scanner_rounded,
                        type: isMaterialConfirmed
                            ? AppButtonType.outlined
                            : AppButtonType.primary,
                        onPressed: () {
                          Navigator.of(context).pop(true);
                        },
                      ),
                      if (Navigator.of(context).canPop()) ...[
                        const SizedBox(height: 8),
                        AppButton(
                          text: 'Back to Household Dashboard',
                          icon: Icons.home_outlined,
                          type: AppButtonType.text,
                          onPressed: () {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildStatusBanner(bool hasDetections) {
    final color = hasDetections ? AppColors.success : AppColors.info;
    final bgColor = hasDetections
        ? AppColors.successContainer
        : AppColors.surfaceVariant;
    final icon = hasDetections
        ? Icons.auto_awesome_rounded
        : Icons.search_off_rounded;
    final title = hasDetections
        ? 'Waste Detection Complete'
        : 'Scan Complete — No Waste Objects Detected';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                if (widget.result.modelVersion != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Model: ${widget.result.modelVersion}'
                    '${widget.result.modelClasses.isNotEmpty ? ' • Classes: ${widget.result.modelClasses.join(', ')}' : ''}',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
                if (widget.result.requiresManualConfirmation ||
                    widget.result.confidenceTier != 'none') ...[
                  const SizedBox(height: 4),
                  Text(
                    widget.result.requiresManualConfirmation
                        ? 'Confidence Tier: ${widget.result.confidenceTier.toUpperCase()} — Please confirm or correct the material before listing.'
                        : 'Confidence Tier: HIGH — High-confidence AI suggestion (verify visually).',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).caption,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoDetectionCard() {
    return AppCard(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: AppColors.surfaceVariant,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.image_search_rounded,
              size: 36,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No Waste Objects Detected',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'The model analyzed this photo and returned 0 detections above the confidence threshold. Try centering one waste item in brighter lighting.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDetectionCard({
    required String materialName,
    required String aiMaterialName,
    required String aiCategoryId,
    required String activeCategoryId,
    required bool isOverridden,
    required bool? isRecyclable,
    required double? confidence,
    required String confidenceText,
    required DetectedWasteObject? selectedDetection,
  }) {
    final bbox = selectedDetection?.bbox;
    final hasConfidence = confidence != null;
    final progress = hasConfidence ? confidence.clamp(0.0, 1.0) : 0.0;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.result.detections.length > 1
                          ? 'Selected Material Category (#${_selectedIndex + 1})'
                          : 'Material Category',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      materialName,
                      style: TextStyle(
                        fontSize: AppTypography.of(context).sectionHeading,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (isOverridden) ...[
                      const SizedBox(height: 4),
                      Text(
                        'User corrected (AI predicted: $aiMaterialName)',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (isRecyclable != null) _buildRecyclableBadge(isRecyclable),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _showOverridePicker = !_showOverridePicker;
                    }),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: Text(
                      _showOverridePicker ? 'Done' : 'Change',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).buttonText,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (_showOverridePicker) ...[
            const SizedBox(height: 10),
            Text(
              'AI predicted $aiMaterialName ($aiCategoryId). Select the actual material:',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: WasteCategoryInfo.supportedCategories.map((cat) {
                final selected = activeCategoryId == cat.id;
                return ChoiceChip(
                  label: Text(WasteDetectionResult.formatCategoryName(cat.id)),
                  selected: selected,
                  onSelected: (isSel) {
                    if (!isSel) return;
                    setState(() {
                      _overrideCategoryId = cat.id;
                      _showOverridePicker = false;
                    });
                  },
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'AI Confidence (Estimate)',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: hasConfidence
                      ? AppColors.secondaryLight
                      : AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  confidenceText,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).statusChip,
                    fontWeight: FontWeight.bold,
                    color: hasConfidence
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: AppColors.surfaceVariant,
              valueColor: AlwaysStoppedAnimation<Color>(
                hasConfidence ? AppColors.secondary : AppColors.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'AI confidence scores are model estimates — visually verify the material before estimating value or posting a pickup.',
            style: TextStyle(
              fontSize: AppTypography.of(context).caption,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
          if (bbox != null) ...[
            const SizedBox(height: 10),
            Text(
              'Bounding Box: (${bbox.x1.toStringAsFixed(0)}, ${bbox.y1.toStringAsFixed(0)}) → (${bbox.x2.toStringAsFixed(0)}, ${bbox.y2.toStringAsFixed(0)})',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (widget.result.qualityObservation != null &&
              widget.result.qualityObservation!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              widget.result.qualityObservation!,
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w600,
                color: AppColors.warning,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            widget.result.quantityDisclaimer,
            style: TextStyle(
              fontSize: AppTypography.of(context).caption,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationDetailsCard(String activeCategoryId) {
    final saved = _savedConfirmation;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(
              () => _showConfirmDetailsForm = !_showConfirmDetailsForm,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: AppColors.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Verify Weight, Grade & Save Scan Confirmation',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).body,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  _showConfirmDetailsForm
                      ? Icons.expand_less
                      : Icons.expand_more,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
          if (saved != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.successContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    saved.isManuallyCorrected
                        ? 'Manually Corrected: ${WasteDetectionResult.formatCategoryName(saved.confirmedCategory ?? activeCategoryId)} (AI Original: ${WasteDetectionResult.formatCategoryName(saved.primaryCategory)})'
                        : 'Confirmed Category: ${WasteDetectionResult.formatCategoryName(saved.confirmedCategory ?? activeCategoryId)}',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (saved.declaredWeightKg != null)
                    Text(
                      'Weight: ${saved.declaredWeightKg!.toStringAsFixed(2)} kg (${saved.weightVerified ? 'Physically Weighed' : 'Estimated'})',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_showConfirmDetailsForm) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _weightController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Weight (kg, Optional)',
                hintText: 'Enter physically weighed kg',
                prefixIcon: Icon(Icons.scale_outlined),
              ),
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() => _weightVerified = !_weightVerified),
              child: Row(
                children: [
                  Checkbox(
                    value: _weightVerified,
                    onChanged: (v) =>
                        setState(() => _weightVerified = v ?? false),
                  ),
                  Expanded(
                    child: Text(
                      'Physically weighed on scale',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AdaptiveFormPair(
              gap: 10,
              first: DropdownButtonFormField<String>(
                initialValue: _declaredQuality,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Declared Quality',
                ),
                items: const [
                  DropdownMenuItem(value: 'clean', child: Text('Clean')),
                  DropdownMenuItem(value: 'graded', child: Text('Graded')),
                  DropdownMenuItem(value: 'mixed', child: Text('Mixed')),
                  DropdownMenuItem(
                    value: 'contaminated',
                    child: Text('Contaminated'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _declaredQuality = v);
                },
              ),
              second: TextField(
                controller: _gradeController,
                decoration: const InputDecoration(
                  labelText: 'Grade (Optional)',
                  hintText: 'e.g., Clear PET',
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesController,
              decoration: const InputDecoration(
                labelText: 'Correction / Condition Notes (Optional)',
              ),
            ),
            if (_confirmationError != null) ...[
              const SizedBox(height: 8),
              Text(
                _confirmationError!,
                style: TextStyle(
                  color: AppColors.error,
                  fontSize: AppTypography.of(context).secondary,
                ),
              ),
            ],
            if (_confirmationMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _confirmationMessage!,
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: AppTypography.of(context).secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            AppButton(
              text: _savingConfirmation
                  ? 'Saving Confirmation...'
                  : 'Save Confirmation',
              icon: Icons.check_circle_outline,
              isLoading: _savingConfirmation,
              onPressed: _savingConfirmation
                  ? null
                  : () => _submitConfirmation(activeCategoryId),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMaterialConfirmationCard({
    required bool hasDetections,
    required String activeCategoryId,
    required String aiMaterialName,
    String? confidenceText,
  }) {
    return AppCard(
      borderSide: BorderSide(color: AppColors.warning.withValues(alpha: 0.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fact_check_outlined,
                color: AppColors.warning,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hasDetections
                      ? 'Confirm or Correct Uncertain Material'
                      : 'Select Material Manually',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hasDetections
                ? 'AI predicted $aiMaterialName (${confidenceText ?? 'uncertain confidence'}). Confirm this AI suggestion or choose the actual material below before valuing or listing.'
                : 'Choose the actual material category to continue to valuation or create a scrap listing.',
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
          if (hasDetections) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: Text('Confirm $aiMaterialName Suggestion'),
                onPressed: () => setState(() {
                  _explicitlyConfirmed = true;
                }),
              ),
            ),
          ],
          if (!_showOverridePicker) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: WasteCategoryInfo.supportedCategories.map((cat) {
                final selected =
                    _overrideCategoryId == cat.id ||
                    (_explicitlyConfirmed && activeCategoryId == cat.id);
                return ChoiceChip(
                  label: Text(WasteDetectionResult.formatCategoryName(cat.id)),
                  selected: selected,
                  onSelected: (isSel) {
                    if (!isSel) return;
                    setState(() {
                      _overrideCategoryId = cat.id;
                      _explicitlyConfirmed = true;
                    });
                  },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAllDetectionsList(List<DetectedWasteObject> detections) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'All Detected Objects (${detections.length})',
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          ...List.generate(detections.length, (index) {
            final item = detections[index];
            final isSelected = index == _selectedIndex;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => setState(() {
                  _selectedIndex = index;
                  _overrideCategoryId = null;
                  _explicitlyConfirmed = false;
                }),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.secondaryLight
                        : AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.borderLight,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: isSelected
                            ? AppColors.primary
                            : AppColors.surfaceVariant,
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: AppTypography.of(context).statusChip,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? Colors.white
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item.displayLabel,
                          style: TextStyle(
                            fontSize: AppTypography.of(context).body,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        item.formattedConfidence,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          fontWeight: FontWeight.bold,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildGuidanceCard(List<String> guidance) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.secondaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.eco_rounded,
                  color: AppColors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Recycling Guidance',
                style: TextStyle(
                  fontSize: AppTypography.of(context).cardHeading,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...guidance.map(
            (step) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: AppColors.secondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      step,
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecyclableBadge(bool isRecyclable) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isRecyclable
            ? AppColors.successContainer
            : AppColors.errorContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isRecyclable
                ? Icons.recycling_rounded
                : Icons.warning_amber_rounded,
            size: 15,
            color: isRecyclable ? AppColors.success : AppColors.error,
          ),
          const SizedBox(width: 5),
          Text(
            isRecyclable ? 'Recyclable' : 'Non-Recyclable',
            style: TextStyle(
              fontSize: AppTypography.of(context).statusChip,
              fontWeight: FontWeight.bold,
              color: isRecyclable ? AppColors.success : AppColors.error,
            ),
          ),
        ],
      ),
    );
  }
}
