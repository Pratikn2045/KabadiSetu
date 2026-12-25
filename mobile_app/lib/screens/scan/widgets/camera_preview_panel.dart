import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_typography.dart';
import '../../../widgets/app_button.dart';

/// Callback carrying captured image bytes and generated filename.
typedef OnPhotoCaptured = void Function(Uint8List bytes, String fileName);

/// Optional custom camera loader for testing and dependency injection.
typedef CamerasLoader = Future<List<CameraDescription>> Function();

/// Live camera viewfinder for waste material capture supporting Android, iOS,
/// and Flutter Web (`camera_web`), with explicit permission and fallback handling.
class CameraPreviewPanel extends StatefulWidget {
  final OnPhotoCaptured onPhotoCaptured;
  final VoidCallback onFallbackToGallery;
  final VoidCallback onCloseCamera;
  final CamerasLoader? camerasLoader;
  final bool isActiveTab;

  /// Optional test preview child allowing responsive widget verification of the
  /// viewfinder frame and controls without live hardware camera channels.
  final Widget? previewOverride;

  const CameraPreviewPanel({
    super.key,
    required this.onPhotoCaptured,
    required this.onFallbackToGallery,
    required this.onCloseCamera,
    this.camerasLoader,
    this.isActiveTab = true,
    this.previewOverride,
  });

  @override
  State<CameraPreviewPanel> createState() => _CameraPreviewPanelState();
}

enum _CameraInitState {
  loading,
  ready,
  permissionDenied,
  unavailable,
  error,
}

class _CameraPreviewPanelState extends State<CameraPreviewPanel>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _selectedCameraIndex = 0;
  _CameraInitState _initState = _CameraInitState.loading;
  String? _statusMessage;
  bool _isCapturing = false;
  bool _pausedByLifecycle = false;
  FlashMode _flashMode = FlashMode.off;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.previewOverride != null) {
      _initState = _CameraInitState.ready;
    } else if (widget.isActiveTab) {
      _initializeCamera();
    }
  }

  @override
  void didUpdateWidget(covariant CameraPreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previewOverride != null) return;
    if (oldWidget.isActiveTab && !widget.isActiveTab) {
      final controller = _controller;
      _controller = null;
      controller?.dispose();
      _pausedByLifecycle = true;
    } else if (!oldWidget.isActiveTab &&
        widget.isActiveTab &&
        _pausedByLifecycle) {
      _pausedByLifecycle = false;
      if (_cameras.isNotEmpty) {
        _startCameraAt(_selectedCameraIndex);
      } else {
        _initializeCamera();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.previewOverride != null || !widget.isActiveTab) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      final controller = _controller;
      if (controller != null) {
        _pausedByLifecycle = true;
        _controller = null;
        controller.dispose();
      }
    } else if (state == AppLifecycleState.resumed && _pausedByLifecycle) {
      _pausedByLifecycle = false;
      if (_cameras.isNotEmpty) {
        _startCameraAt(_selectedCameraIndex);
      } else {
        _initializeCamera();
      }
    }
  }

  bool get _isCameraPlatformSupported {
    if (kIsWeb) return true;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _initializeCamera() async {
    if (!_isCameraPlatformSupported) {
      if (!mounted) return;
      setState(() {
        _initState = _CameraInitState.unavailable;
        _statusMessage =
            'Live camera preview is enabled for Android, iOS, and Web browsers. Please select an image from your gallery instead.';
      });
      return;
    }

    setState(() {
      _initState = _CameraInitState.loading;
      _statusMessage = null;
    });

    try {
      final loader = widget.camerasLoader ?? availableCameras;
      final cameras = await loader().timeout(const Duration(seconds: 5));
      if (!mounted) return;

      if (cameras.isEmpty) {
        setState(() {
          _initState = _CameraInitState.unavailable;
          _statusMessage =
              'No camera was detected on this device. You can select a waste image from your gallery.';
        });
        return;
      }

      final backIndex = cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _cameras = cameras;
      _selectedCameraIndex = backIndex >= 0 ? backIndex : 0;

      await _startCameraAt(_selectedCameraIndex);
    } on CameraException catch (e) {
      _handleCameraException(e);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initState = _CameraInitState.unavailable;
        _statusMessage =
            'Camera initialization could not complete on this device ($e). Use Gallery selection to continue.';
      });
    }
  }

  Future<void> _startCameraAt(int index) async {
    if (_cameras.isEmpty) return;

    final previous = _controller;
    _controller = null;
    await previous?.dispose();

    final controller = CameraController(
      _cameras[index],
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await controller.initialize().timeout(const Duration(seconds: 6));
      if (!kIsWeb) {
        await controller.setFlashMode(FlashMode.off).catchError((_) {});
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _flashMode = FlashMode.off;
        _initState = _CameraInitState.ready;
      });
    } on CameraException catch (e) {
      await controller.dispose();
      _handleCameraException(e);
    } catch (e) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _initState = _CameraInitState.error;
        _statusMessage = 'Unable to open camera preview: $e';
      });
    }
  }

  void _handleCameraException(CameraException e) {
    if (!mounted) return;
    final code = e.code.toLowerCase();
    final isPermission = code.contains('access') ||
        code.contains('permission') ||
        code.contains('denied');

    setState(() {
      _initState =
          isPermission ? _CameraInitState.permissionDenied : _CameraInitState.error;
      _statusMessage = isPermission
          ? 'Camera permission was denied. Enable camera access in browser/device settings or pick a photo from your gallery.'
          : (e.description ?? 'Camera could not be started (${e.code}).');
    });
  }

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final XFile captured = await controller.takePicture();
      final bytes = await captured.readAsBytes();
      if (!mounted) return;

      final filename = captured.name.isNotEmpty
          ? captured.name
          : 'capture_${DateTime.now().millisecondsSinceEpoch}.jpg';
      widget.onPhotoCaptured(bytes, filename);
    } on CameraException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Capture failed: ${e.description ?? e.code}'),
          backgroundColor: AppColors.error,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not read captured photo: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isCapturing = false);
      }
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || kIsWeb) return;
    final nextMode =
        _flashMode == FlashMode.off ? FlashMode.torch : FlashMode.off;
    try {
      await controller.setFlashMode(nextMode);
      if (mounted) {
        setState(() => _flashMode = nextMode);
      }
    } catch (_) {
      // Flash may be unsupported on front cameras or some Android hardware.
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    final nextIndex = (_selectedCameraIndex + 1) % _cameras.length;
    setState(() {
      _selectedCameraIndex = nextIndex;
      _initState = _CameraInitState.loading;
    });
    await _startCameraAt(nextIndex);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF0E1D15),
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.7),
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    switch (_initState) {
      case _CameraInitState.loading:
        return Semantics(
          liveRegion: true,
          label: 'Starting camera preview',
          child: SizedBox(
            height: 360,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
                ),
                const SizedBox(height: 16),
                Text(
                  'Starting camera preview...',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: AppTypography.of(context).body,
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: widget.onCloseCamera,
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: AppColors.accent),
                  ),
                ),
              ],
            ),
          ),
        );

      case _CameraInitState.permissionDenied:
      case _CameraInitState.unavailable:
      case _CameraInitState.error:
        final icon = _initState == _CameraInitState.permissionDenied
            ? Icons.no_photography_rounded
            : Icons.videocam_off_rounded;
        final title = _initState == _CameraInitState.permissionDenied
            ? 'Camera Permission Required'
            : 'Camera Unavailable';

        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 36, color: AppColors.accent),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: AppTypography.of(context).cardHeading,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _statusMessage ??
                    'Please select an image from your gallery instead.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontSize: AppTypography.of(context).secondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              AppButton(
                text: 'Choose from Gallery',
                icon: Icons.photo_library_rounded,
                onPressed: widget.onFallbackToGallery,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _initializeCamera,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                        minimumSize: const Size(0, 44),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: widget.onCloseCamera,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accent,
                        side: const BorderSide(color: AppColors.accent),
                        minimumSize: const Size(0, 44),
                      ),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

      case _CameraInitState.ready:
        final controller = _controller;
        final double aspectRatio = widget.previewOverride != null
            ? 4 / 3
            : (controller != null && controller.value.aspectRatio > 0
                ? (kIsWeb
                    ? controller.value.aspectRatio.clamp(1.1, 1.78)
                    : (1 / controller.value.aspectRatio).clamp(0.75, 1.35))
                : 4 / 3);
        final previewW = controller?.value.previewSize?.width ?? 640;
        final previewH = controller?.value.previewSize?.height ?? 480;
        final fittedW = kIsWeb ? previewW : previewH;
        final fittedH = kIsWeb ? previewH : previewW;
        final maxViewHeight = (MediaQuery.sizeOf(context).height * 0.56).clamp(
          220.0,
          460.0,
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Camera Viewfinder bounded safely so controls remain visible on 360x640 phones
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxViewHeight),
              child: AspectRatio(
                aspectRatio: aspectRatio,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.previewOverride ??
                        ClipRect(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: fittedW,
                              height: fittedH,
                              child: CameraPreview(controller!),
                            ),
                          ),
                        ),

                  // Top toolbar overlay
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _OverlayIconButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Close Camera',
                          onPressed: widget.onCloseCamera,
                        ),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.center_focus_weak_rounded,
                                  size: 14,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Material Frame',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: AppTypography.of(context)
                                        .statusChip,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!kIsWeb && controller != null)
                              _OverlayIconButton(
                                icon: _flashMode == FlashMode.torch
                                    ? Icons.flash_on_rounded
                                    : Icons.flash_off_rounded,
                                tooltip: 'Toggle Flash',
                                onPressed: _toggleFlash,
                              ),
                            if (_cameras.length > 1) ...[
                              const SizedBox(width: 8),
                              _OverlayIconButton(
                                icon: Icons.cameraswitch_rounded,
                                tooltip: 'Switch Camera',
                                onPressed: _switchCamera,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Subtle rounded-corner material scanning reticle
                  IgnorePointer(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final shortest = constraints.maxWidth <
                                constraints.maxHeight
                            ? constraints.maxWidth
                            : constraints.maxHeight;
                        final frameSize =
                            (shortest * 0.62).clamp(132.0, 230.0);

                        return Center(
                          child: CustomPaint(
                            size: Size(frameSize, frameSize),
                            painter: _MaterialFramePainter(
                              cornerColor: AppColors.accent,
                              subtleBorderColor:
                                  Colors.white.withValues(alpha: 0.24),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            ),

            // Instruction + Helper Banner cleanly separated below viewfinder
            Container(
              width: double.infinity,
              color: const Color(0xFF10241A),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                children: [
                  Text(
                    'Place one waste item inside the frame.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: AppTypography.of(context).secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Avoid cluttered backgrounds for better recognition.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: AppTypography.of(context).caption,
                    ),
                  ),
                ],
              ),
            ),

            // Bottom camera controls bar with balanced spacing
            Container(
              color: const Color(0xFF0A1610),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Flexible(
                    child: _LabeledControlButton(
                      icon: Icons.photo_library_rounded,
                      label: 'Gallery',
                      tooltip: 'Select image from gallery',
                      onPressed: widget.onFallbackToGallery,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: 'Capture waste photo',
                    child: GestureDetector(
                      onTap: _isCapturing || controller == null
                          ? null
                          : _capturePhoto,
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.accent.withValues(alpha: 0.9),
                            width: 3,
                          ),
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                        child: Center(
                          child: _isCapturing
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Container(
                                  width: 50,
                                  height: 50,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: _cameras.length > 1
                        ? _LabeledControlButton(
                            icon: Icons.cameraswitch_rounded,
                            label: 'Flip',
                            tooltip: 'Switch camera',
                            onPressed: _switchCamera,
                          )
                        : _LabeledControlButton(
                            icon: Icons.close_rounded,
                            label: 'Close',
                            tooltip: 'Close camera',
                            onPressed: widget.onCloseCamera,
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
    }
  }
}

/// Custom painter drawing subtle rounded-corner L-brackets and faint frame perimeter
/// tailored for object/material scanning rather than face detection boxes.
class _MaterialFramePainter extends CustomPainter {
  final Color cornerColor;
  final Color subtleBorderColor;

  _MaterialFramePainter({
    required this.cornerColor,
    required this.subtleBorderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const double radius = 18.0;
    const double arm = 26.0;

    // Subtle hairline outline so the scan area feels open and unobtrusive
    final subtlePaint = Paint()
      ..color = subtleBorderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(radius)),
      subtlePaint,
    );

    // Rounded corner brackets
    final cornerPaint = Paint()
      ..color = cornerColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    final path = Path()
      // Top-left bracket
      ..moveTo(0, arm)
      ..lineTo(0, radius)
      ..arcToPoint(
        const Offset(radius, 0),
        radius: const Radius.circular(radius),
      )
      ..lineTo(arm, 0)
      // Top-right bracket
      ..moveTo(size.width - arm, 0)
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(
        Offset(size.width, radius),
        radius: const Radius.circular(radius),
      )
      ..lineTo(size.width, arm)
      // Bottom-right bracket
      ..moveTo(size.width, size.height - arm)
      ..lineTo(size.width, size.height - radius)
      ..arcToPoint(
        Offset(size.width - radius, size.height),
        radius: const Radius.circular(radius),
      )
      ..lineTo(size.width - arm, size.height)
      // Bottom-left bracket
      ..moveTo(arm, size.height)
      ..lineTo(radius, size.height)
      ..arcToPoint(
        Offset(0, size.height - radius),
        radius: const Radius.circular(radius),
      )
      ..lineTo(0, size.height - arm);

    canvas.drawPath(path, cornerPaint);

    // Subtle center alignment crosshair (object-centering aid)
    final center = Offset(size.width / 2, size.height / 2);
    final crossPaint = Paint()
      ..color = cornerColor.withValues(alpha: 0.45)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx - 8, center.dy),
      Offset(center.dx + 8, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 8),
      Offset(center.dx, center.dy + 8),
      crossPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MaterialFramePainter oldDelegate) {
    return cornerColor != oldDelegate.cornerColor ||
        subtleBorderColor != oldDelegate.subtleBorderColor;
  }
}

class _OverlayIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.48),
      shape: const CircleBorder(),
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}

class _LabeledControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  const _LabeledControlButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: AppTypography.of(context).caption,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
