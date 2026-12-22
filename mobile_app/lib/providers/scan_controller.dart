import 'package:flutter/foundation.dart';
import '../models/waste_detection_result.dart';
import '../services/waste_detection_service.dart';
import '../services/waste_image_picker_service.dart';

/// Lifecycle states for the Waste Scanner screen.
enum ScanStage {
  empty,
  camera,
  imageSelected,
  scanning,
  modelNotConfigured,
  backendUnavailable,
  error,
}

/// Manages waste image selection, validation, backend model status, and scanning state.
class ScanController extends ChangeNotifier {
  final WasteDetectionClient _detectionClient;
  final WasteImagePickerService _pickerService;

  ScanController({
    WasteDetectionClient? detectionClient,
    WasteImagePickerService? pickerService,
  })  : _detectionClient = detectionClient ?? WasteDetectionService(),
        _pickerService = pickerService ?? WasteImagePickerService();

  ScanStage _stage = ScanStage.empty;
  PickedWasteImage? _selectedImage;
  WasteDetectionResponse? _lastResponse;
  VisionModelStatus? _visionStatus;
  String? _errorMessage;
  bool _isPickingImage = false;
  List<WasteCategoryInfo> _categories = WasteCategoryInfo.supportedCategories;

  ScanStage get stage => _stage;
  PickedWasteImage? get selectedImage => _selectedImage;
  WasteDetectionResponse? get lastResponse => _lastResponse;
  VisionModelStatus? get visionStatus => _visionStatus;
  String? get errorMessage => _errorMessage;
  bool get isPickingImage => _isPickingImage;
  bool get isScanning => _stage == ScanStage.scanning;
  bool get hasImage => _selectedImage != null;
  List<WasteCategoryInfo> get categories => _categories;
  String get backendBaseUrl => _detectionClient.baseUrl;

  Future<void> loadInitialData() async {
    final results = await Future.wait([
      _detectionClient.fetchSupportedCategories(),
      _detectionClient.fetchVisionStatus(),
    ]);
    _categories = results[0] as List<WasteCategoryInfo>;
    _visionStatus = results[1] as VisionModelStatus?;
    notifyListeners();
  }

  Future<void> loadSupportedCategories() async {
    _categories = await _detectionClient.fetchSupportedCategories();
    notifyListeners();
  }

  Future<void> refreshVisionStatus() async {
    _visionStatus = await _detectionClient.fetchVisionStatus();
    notifyListeners();
  }

  void openCamera() {
    if (_stage == ScanStage.scanning) return;
    _errorMessage = null;
    _lastResponse = null;
    _stage = ScanStage.camera;
    notifyListeners();
  }

  void closeCamera() {
    if (_stage == ScanStage.scanning) return;
    _stage = _selectedImage != null ? ScanStage.imageSelected : ScanStage.empty;
    notifyListeners();
  }

  /// Selects an image from the gallery and validates format & size.
  /// Returns `true` if a valid image was selected, `false` if cancelled.
  Future<bool> pickFromGallery() async {
    if (_isPickingImage || _stage == ScanStage.scanning) return false;

    _isPickingImage = true;
    notifyListeners();

    try {
      final picked = await _pickerService.pickFromGallery();
      if (picked == null) {
        return false;
      }
      _selectedImage = picked;
      _lastResponse = null;
      _errorMessage = null;
      _stage = ScanStage.imageSelected;
      return true;
    } on WasteImageValidationException catch (e) {
      _errorMessage = e.message;
      _stage = ScanStage.error;
      return false;
    } finally {
      _isPickingImage = false;
      notifyListeners();
    }
  }

  /// Validates and stores bytes captured from the live camera panel.
  void setCapturedPhoto({
    required Uint8List bytes,
    required String fileName,
  }) {
    if (_stage == ScanStage.scanning) return;
    try {
      final validated = _pickerService.validateImageBytes(
        bytes: bytes,
        fileName: fileName,
      );
      _selectedImage = validated;
      _lastResponse = null;
      _errorMessage = null;
      _stage = ScanStage.imageSelected;
    } on WasteImageValidationException catch (e) {
      _errorMessage = e.message;
      _stage = ScanStage.error;
    }
    notifyListeners();
  }

  /// Removes the selected image and returns cleanly to the empty state.
  void removeImage() {
    if (_stage == ScanStage.scanning) return;
    _selectedImage = null;
    _lastResponse = null;
    _errorMessage = null;
    _stage = ScanStage.empty;
    notifyListeners();
  }

  /// Validates an image exists, prevents duplicate requests, and submits to
  /// `/api/v1/vision/detect`.
  Future<WasteDetectionResult?> scanSelectedMaterial() async {
    if (_stage == ScanStage.scanning) {
      return null;
    }

    final image = _selectedImage;
    if (image == null || image.bytes.isEmpty) {
      _errorMessage = 'Please select or capture a waste image before analyzing.';
      _stage = ScanStage.error;
      notifyListeners();
      return null;
    }

    _stage = ScanStage.scanning;
    _errorMessage = null;
    notifyListeners();

    final response = await _detectionClient.analyzeWasteImage(
      imageBytes: image.bytes,
      fileName: image.fileName,
    );

    _lastResponse = response;

    if (response.isSuccess && response.result != null) {
      _stage = ScanStage.imageSelected;
      notifyListeners();
      return response.result;
    }

    if (response.isModelNotConfigured) {
      _stage = ScanStage.modelNotConfigured;
      notifyListeners();
      return null;
    }

    if (response.isBackendUnavailable) {
      _stage = ScanStage.backendUnavailable;
      notifyListeners();
      return null;
    }

    _errorMessage = response.message;
    _stage = ScanStage.error;
    notifyListeners();
    return null;
  }
}
