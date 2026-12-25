import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/waste_detection_result.dart';
import '../../providers/scan_controller.dart';
import '../../services/waste_detection_service.dart';
import '../../services/waste_image_picker_service.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import 'scan_result_screen.dart';
import 'widgets/camera_preview_panel.dart';
import 'widgets/image_preview_card.dart';
import 'widgets/scanning_overlay.dart';

/// AI Waste Scanner Screen (Phase 2C + Backend Vision Integration).
///
/// Connects camera/gallery capture to FastAPI `POST /api/v1/vision/detect`
/// and `GET /api/v1/vision/status` via [ScanController].
class ScanScreen extends StatefulWidget {
  final ScanController? controller;
  final WasteDetectionClient? detectionClient;
  final ImagePicker? imagePicker;
  final bool embeddedInShell;
  final bool isActiveTab;

  const ScanScreen({
    super.key,
    this.controller,
    this.detectionClient,
    this.imagePicker,
    this.embeddedInShell = false,
    this.isActiveTab = true,
  });

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  late final ScanController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = ScanController(
        detectionClient: widget.detectionClient,
        pickerService: WasteImagePickerService(picker: widget.imagePicker),
      );
      _ownsController = true;
    }
    _controller.loadInitialData();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _handleGalleryPick() async {
    final selected = await _controller.pickFromGallery();
    if (!mounted) return;
    if (!selected && _controller.stage != ScanStage.error) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image selection cancelled.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _handleAnalyzeMaterial() async {
    final WasteDetectionResult? result = await _controller
        .scanSelectedMaterial();
    if (!mounted || result == null) return;

    final shouldReset = await Navigator.of(context).push<bool>(
      PageTransitions.slideFadeRoute(
        ScanResultScreen(
          result: result,
          imageBytes: _controller.selectedImage?.bytes,
        ),
      ),
    );
    if (mounted && shouldReset == true) {
      _controller.removeImage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = ScreenSize.of(context);
    final suppressInnerAppBar =
        widget.embeddedInShell && screen != ScreenSize.mobile;
    final canReset = (_controller.hasImage ||
            _controller.stage == ScanStage.camera) &&
        !_controller.isScanning;

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final content = SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              0,
              20,
              0,
              widget.embeddedInShell
                  ? AppConstants.floatingOverlayBottomClearance
                  : 20,
            ),
            child: ResponsivePageContainer(
              desktopMaxWidth: AppConstants.desktopMaxWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (suppressInnerAppBar && canReset) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        style: AdaptiveButtonStyles.inlineOutlined,
                        onPressed: _controller.removeImage,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Reset Scanner'),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _buildHeaderBanner(),
                  if (_controller.visionStatus != null) ...[
                    const SizedBox(height: 12),
                    _buildModelAvailabilityStrip(_controller.visionStatus!),
                  ],
                  const SizedBox(height: 16),
                  ResponsiveSplitView(
                    primaryFlex: 6,
                    secondaryFlex: 5,
                    splitMinWidth: 960,
                    gap: 20,
                    primary: _buildActiveStage(),
                    secondary: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildInstructionsCard(),
                        const SizedBox(height: 16),
                        _buildSupportedClassesCard(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        );

        if (suppressInnerAppBar) {
          return Theme(
            data: AppTheme.themeForContext(context),
            child: Material(
              color: AppColors.background,
              child: content,
            ),
          );
        }

        return Theme(
          data: AppTheme.themeForContext(context),
          child: Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              title: const Text('AI Waste Scanner'),
              actions: [
                if (canReset)
                  IconButton(
                    onPressed: _controller.removeImage,
                    tooltip: 'Reset Scanner',
                    icon: const Icon(Icons.refresh_rounded),
                  ),
              ],
            ),
            body: content,
          ),
        );
      },
    );
  }

  Widget _buildHeaderBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.2),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.qr_code_scanner_rounded,
              color: AppColors.accent,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Identify Recyclable Waste',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Capture with your camera or upload a photo to detect recyclable items.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: Colors.white,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModelAvailabilityStrip(VisionModelStatus status) {
    final isReady = status.configured;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isReady
            ? AppColors.successContainer
            : AppColors.warningContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isReady ? AppColors.success : AppColors.warning).withValues(
            alpha: 0.4,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isReady ? Icons.check_circle_outline_rounded : Icons.info_outline,
            size: 18,
            color: isReady ? AppColors.success : AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isReady
                  ? 'AI Model Ready (${status.modelName})'
                  : 'AI model is not configured yet (weights expected at ${status.modelPath}).',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveStage() {
    switch (_controller.stage) {
      case ScanStage.empty:
        return _buildEntryCaptureCard();
      case ScanStage.camera:
        return CameraPreviewPanel(
          isActiveTab: widget.isActiveTab,
          onPhotoCaptured: (bytes, fileName) {
            _controller.setCapturedPhoto(bytes: bytes, fileName: fileName);
          },
          onFallbackToGallery: _handleGalleryPick,
          onCloseCamera: _controller.closeCamera,
        );
      case ScanStage.imageSelected:
        return ImagePreviewCard(
          image: _controller.selectedImage!,
          isBusy: _controller.isScanning,
          onScanMaterial: _handleAnalyzeMaterial,
          onRetakeCamera: _controller.openCamera,
          onChooseAnother: _handleGalleryPick,
          onRemoveImage: _controller.removeImage,
        );
      case ScanStage.scanning:
        return _buildScanningCard();
      case ScanStage.modelNotConfigured:
        return _buildModelNotConfiguredCard();
      case ScanStage.backendUnavailable:
        return _buildBackendUnavailableCard();
      case ScanStage.error:
        return _buildErrorCard();
    }
  }

  bool get _isDesktopOrWebHost =>
      kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS);

  Widget _buildEntryCaptureCard() {
    final isDesktopOrWeb = _isDesktopOrWebHost;
    return AppCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.secondaryLight.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
                width: 1.5,
              ),
            ),
            child: Column(
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.accent, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(
                    isDesktopOrWeb
                        ? Icons.upload_file_rounded
                        : Icons.camera_enhance_rounded,
                    size: 36,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Ready to Scan a Waste Item',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isDesktopOrWeb
                      ? 'Upload a photo from your computer, or capture with a connected webcam if allowed. Supported: ${WasteImageConstraints.supportedFormatsLabel} • Max ${WasteImageConstraints.maxSizeLabel}'
                      : 'Supported formats: ${WasteImageConstraints.supportedFormatsLabel} • Max ${WasteImageConstraints.maxSizeLabel}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (isDesktopOrWeb) ...[
            AppButton(
              text: _controller.isPickingImage
                  ? 'Opening Gallery...'
                  : 'Select Image from Gallery',
              icon: Icons.photo_library_rounded,
              isLoading: _controller.isPickingImage,
              onPressed: _handleGalleryPick,
            ),
            const SizedBox(height: 12),
            AppButton(
              text: 'Scan with Camera',
              icon: Icons.camera_alt_rounded,
              type: AppButtonType.outlined,
              onPressed: _controller.openCamera,
            ),
          ] else ...[
            AppButton(
              text: 'Scan with Camera',
              icon: Icons.camera_alt_rounded,
              onPressed: _controller.openCamera,
            ),
            const SizedBox(height: 12),
            AppButton(
              text: _controller.isPickingImage
                  ? 'Opening Gallery...'
                  : 'Select Image from Gallery',
              icon: Icons.photo_library_rounded,
              type: AppButtonType.outlined,
              isLoading: _controller.isPickingImage,
              onPressed: _handleGalleryPick,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScanningCard() {
    final image = _controller.selectedImage;
    return Semantics(
      liveRegion: true,
      label: 'Analyzing material. Waiting for backend detection response.',
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: double.infinity,
                height: 260,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (image != null)
                      Image.memory(image.bytes, fit: BoxFit.cover)
                    else
                      Container(color: AppColors.primaryDark),
                    const ScanningOverlay(
                      statusText: 'Uploading photo & running YOLOv8...',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(6)),
              child: LinearProgressIndicator(minHeight: 5),
            ),
            const SizedBox(height: 12),
            Text(
              'Analyzing Material...',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTypography.of(context).body,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            if (image != null) ...[
              const SizedBox(height: 4),
              Text(
                'Uploading ${image.fileName} (${image.format} • ${image.formattedSize})',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  fontWeight: FontWeight.w500,
                  color: AppColors.primary,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Sending to ${_controller.backendBaseUrl}${AppConstants.apiV1Prefix}/vision/detect',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTypography.of(context).caption,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelNotConfiguredCard() {
    final image = _controller.selectedImage;
    final response = _controller.lastResponse;
    final weightsPath =
        response?.expectedWeightsPath ?? 'ai_vision/models/best.pt';

    return AppCard(
      backgroundColor: Colors.white,
      borderSide: BorderSide(color: AppColors.warning.withValues(alpha: 0.5)),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: double.infinity,
                height: 170,
                child: Image.memory(image.bytes, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.model_training_rounded,
                  color: AppColors.warning,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI model is not configured yet',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).body,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        response?.message ?? 'Trained YOLOv8 waste detection weights are missing on the backend.',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          color: AppColors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Install trained weights at: $weightsPath',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).caption,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            text: 'Retry Scan',
            icon: Icons.refresh_rounded,
            onPressed: _handleAnalyzeMaterial,
          ),
          const SizedBox(height: 10),
          _buildSecondaryRecoveryButtons(),
        ],
      ),
    );
  }

  Widget _buildBackendUnavailableCard() {
    final image = _controller.selectedImage;
    final response = _controller.lastResponse;
    final bool isTimeout = response?.status == WasteDetectionStatus.timeout;

    return AppCard(
      backgroundColor: Colors.white,
      borderSide: BorderSide(color: AppColors.warning.withValues(alpha: 0.45)),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: double.infinity,
                height: 170,
                child: Image.memory(image.bytes, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isTimeout ? Icons.timer_off_rounded : Icons.cloud_off_rounded,
                  color: AppColors.warning,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isTimeout
                            ? 'AI Recognition Timed Out'
                            : 'AI Recognition Currently Unavailable',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).body,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        response?.message ?? 'AI waste recognition backend is currently unavailable.',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          color: AppColors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                      if (response?.technicalDetail != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          response!.technicalDetail!,
                          style: TextStyle(
                            fontSize: AppTypography.of(context).caption,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            text: 'Retry Scan',
            icon: Icons.refresh_rounded,
            onPressed: _handleAnalyzeMaterial,
          ),
          const SizedBox(height: 10),
          _buildSecondaryRecoveryButtons(),
        ],
      ),
    );
  }

  Widget _buildSecondaryRecoveryButtons() {
    return Row(
      children: [
        Expanded(
          child: AppButton(
            text: 'Choose Another',
            icon: Icons.photo_library_outlined,
            type: AppButtonType.outlined,
            height: 46,
            onPressed: _handleGalleryPick,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: AppButton(
            text: 'Remove Image',
            icon: Icons.delete_outline_rounded,
            type: AppButtonType.outlined,
            height: 46,
            onPressed: _controller.removeImage,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorCard() {
    final lastResp = _controller.lastResponse;
    final msg = _controller.errorMessage ?? 'An unexpected error occurred.';
    final lowerMsg = msg.toLowerCase();
    final bool isTimeout = lastResp?.status == WasteDetectionStatus.timeout ||
        lowerMsg.contains('timed out') ||
        lowerMsg.contains('timeout');
    final bool isImageError = !isTimeout &&
        (lowerMsg.contains('unsupported') ||
            lowerMsg.contains('valid readable image') ||
            lowerMsg.contains('empty') ||
            lowerMsg.contains('too large') ||
            lowerMsg.contains('mb limit'));

    final IconData icon = isTimeout
        ? Icons.timer_off_rounded
        : isImageError
            ? Icons.broken_image_outlined
            : Icons.error_outline_rounded;
    final Color toneColor = isTimeout ? AppColors.warning : AppColors.error;
    final Color toneBg =
        isTimeout ? AppColors.warningContainer : AppColors.errorContainer;
    final String heading = isTimeout
        ? 'AI Recognition Timed Out'
        : isImageError
            ? 'Unsupported or Invalid Image'
            : 'Unable to Complete Scan';

    return AppCard(
      borderSide: BorderSide(color: toneColor.withValues(alpha: 0.4)),
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: toneBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: toneColor,
              size: 32,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            heading,
            style: TextStyle(
              fontSize: AppTypography.of(context).cardHeading,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            msg,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          if (_controller.hasImage) ...[
            AppButton(
              text: 'Retry Scan',
              icon: Icons.refresh_rounded,
              onPressed: _handleAnalyzeMaterial,
            ),
            const SizedBox(height: 10),
          ],
          AppButton(
            text: 'Select Image from Gallery',
            icon: Icons.photo_library_outlined,
            type: AppButtonType.outlined,
            onPressed: _handleGalleryPick,
          ),
          if (_controller.hasImage) ...[
            const SizedBox(height: 8),
            AppButton(
              text: 'Remove Image',
              icon: Icons.delete_outline_rounded,
              type: AppButtonType.text,
              onPressed: _controller.removeImage,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInstructionsCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lightbulb_outline_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Capture Tips for Best Results',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).body,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildTipRow(
            Icons.wb_sunny_outlined,
            'Photograph the item in bright, even lighting without glare.',
          ),
          const SizedBox(height: 8),
          _buildTipRow(
            Icons.center_focus_strong_outlined,
            'Center one waste item in frame before analyzing.',
          ),
          const SizedBox(height: 8),
          _buildTipRow(
            Icons.layers_clear_outlined,
            'Use a plain background and upload JPG, PNG, or WEBP under 10 MB.',
          ),
        ],
      ),
    );
  }

  Widget _buildTipRow(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: AppColors.secondary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSupportedClassesCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Supported Waste Categories',
            style: TextStyle(
              fontSize: AppTypography.of(context).body,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Aligned with backend taxonomy:',
            style: TextStyle(
              fontSize: AppTypography.of(context).secondary,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _controller.categories.map((category) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: category.recyclable
                      ? AppColors.secondaryLight
                      : AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: category.recyclable
                        ? AppColors.accent
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      category.recyclable
                          ? Icons.recycling_rounded
                          : Icons.compost_rounded,
                      size: 14,
                      color: category.recyclable
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        category.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).secondary,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
