import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/providers/scan_controller.dart';
import 'package:mobile_app/screens/scan/scan_result_screen.dart';
import 'package:mobile_app/screens/scan/scan_screen.dart';
import 'package:mobile_app/screens/scan/widgets/camera_preview_panel.dart';
import 'package:mobile_app/screens/scan/widgets/detection_bounding_box_overlay.dart';
import 'package:mobile_app/services/waste_detection_service.dart';
import 'package:mobile_app/services/waste_image_picker_service.dart';

final Uint8List _valid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _MemoryXFile extends XFile {
  final Uint8List _bytes;
  final String _fileName;

  _MemoryXFile(this._bytes, {required String name})
      : _fileName = name,
        super.fromData(_bytes, name: name, mimeType: 'image/png');

  @override
  String get name => _fileName;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;
}

class _FakeImagePicker extends ImagePicker {
  final XFile? fileToReturn;
  final PlatformException? exceptionToThrow;

  _FakeImagePicker({this.fileToReturn, this.exceptionToThrow});

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    if (exceptionToThrow != null) {
      throw exceptionToThrow!;
    }
    return fileToReturn;
  }
}

class _FakeDetectionClient implements WasteDetectionClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8000';

  final Future<WasteDetectionResponse> Function()? handler;
  final WasteDetectionResponse? fixedResponse;
  final VisionModelStatus? visionStatus;
  int callCount = 0;

  _FakeDetectionClient({
    this.fixedResponse,
    this.handler,
    this.visionStatus,
  });

  @override
  Future<VisionModelStatus?> fetchVisionStatus() async => visionStatus;

  @override
  Future<WasteDetectionResponse> analyzeWasteImage({
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    callCount++;
    if (handler != null) {
      return handler!();
    }
    return fixedResponse!;
  }

  @override
  Future<List<WasteCategoryInfo>> fetchSupportedCategories() async {
    return WasteCategoryInfo.supportedCategories;
  }
}

void main() {
  group('Phase 2C: Image Validation Tests', () {
    final validator = WasteImagePickerService();

    test('Accepts valid PNG within 10 MB limit', () {
      final picked = validator.validateImageBytes(
        bytes: _valid1x1Png,
        fileName: 'bottle.png',
      );
      expect(picked.format, 'PNG');
      expect(picked.sizeBytes, _valid1x1Png.length);
    });

    test('Rejects empty, unsupported format, and >10 MB images', () {
      expect(
        () => validator.validateImageBytes(bytes: Uint8List(0), fileName: 'empty.png'),
        throwsA(isA<WasteImageValidationException>()),
      );
      expect(
        () => validator.validateImageBytes(
          bytes: Uint8List.fromList([1, 2, 3, 4, 5]),
          fileName: 'notes.txt',
        ),
        throwsA(isA<WasteImageValidationException>()),
      );

      final oversized = Uint8List(WasteImageConstraints.maxFileSizeBytes + 1);
      oversized[0] = 0xFF;
      oversized[1] = 0xD8;
      oversized[2] = 0xFF;
      expect(
        () => validator.validateImageBytes(bytes: oversized, fileName: 'huge.jpg'),
        throwsA(isA<WasteImageValidationException>()),
      );
    });
  });

  group('Vision Backend Integration Service Tests', () {
    test('Calls POST /api/v1/vision/detect and parses single and multiple detections',
        () async {
      late String capturedPath;
      late String capturedMethod;

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/v1/vision/detect') {
          capturedPath = request.url.path;
          capturedMethod = request.method;
          return http.Response(
            jsonEncode({
              'success': true,
              'model': 'best.pt',
              'detections': [
                {
                  'class_id': 3,
                  'class_name': 'metal',
                  'confidence': 0.78,
                  'bbox': {'x1': 50.0, 'y1': 40.0, 'x2': 180.0, 'y2': 220.0},
                },
                {
                  'class_id': 0,
                  'class_name': 'plastic',
                  'confidence': 0.91,
                  'bbox': {'x1': 200.0, 'y1': 60.0, 'x2': 380.0, 'y2': 300.0},
                },
              ],
              'detection_count': 2,
              'image_width': 640,
              'image_height': 480,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final service = WasteDetectionService(
        baseUrl: 'http://127.0.0.1:8000',
        httpClient: mockClient,
      );

      final response = await service.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'mixed.png',
      );

      expect(capturedMethod, 'POST');
      expect(capturedPath, '/api/v1/vision/detect');
      expect(response.isSuccess, isTrue);
      expect(response.result!.detectionCount, 2);
      expect(response.result!.modelVersion, 'best.pt');
      expect(response.result!.imageWidth, 640);
      expect(response.result!.imageHeight, 480);
      // Highest confidence item first
      expect(response.result!.detections[0].className, 'plastic');
      expect(response.result!.detections[0].formattedConfidence, '91.0%');
      expect(response.result!.detections[1].className, 'metal');
    });

    test('Parses zero detections without fabricating predictions', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'model': 'best.pt',
            'detections': [],
            'detection_count': 0,
            'image_width': 640,
            'image_height': 480,
          }),
          200,
        );
      });

      final service = WasteDetectionService(httpClient: mockClient);
      final response = await service.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'empty.png',
      );

      expect(response.isSuccess, isTrue);
      expect(response.result!.hasDetections, isFalse);
      expect(response.result!.detectionCount, 0);
      expect(response.result!.confidence, isNull);
    });

    test('Returns modelNotConfigured when backend responds with 503', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/v1/vision/status') {
          return http.Response(
            jsonEncode({
              'configured': false,
              'weights_present': false,
              'runtime_available': false,
              'model_path': 'ai_vision/models/best.pt',
              'model_name': 'best.pt',
              'expected_classes': ['plastic', 'paper'],
              'message': 'AI model is not configured yet.',
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'detail': {
              'error_code': 'model_not_configured',
              'message': 'AI model is not configured yet.',
              'expected_weights_path': 'ai_vision/models/best.pt',
            },
          }),
          503,
        );
      });

      final service = WasteDetectionService(httpClient: mockClient);
      final status = await service.fetchVisionStatus();
      expect(status, isNotNull);
      expect(status!.configured, isFalse);
      expect(status.modelPath, 'ai_vision/models/best.pt');

      final response = await service.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'bottle.png',
      );
      expect(response.status, WasteDetectionStatus.modelNotConfigured);
      expect(response.isModelNotConfigured, isTrue);
      expect(response.expectedWeightsPath, 'ai_vision/models/best.pt');
    });

    test('Handles network timeout, offline ClientException, HTTP 500, and invalid JSON',
        () async {
      // 1. TimeoutException
      final timeoutService = WasteDetectionService(
        timeout: const Duration(milliseconds: 20),
        httpClient: MockClient((_) async {
          await Future.delayed(const Duration(milliseconds: 100));
          return http.Response('{}', 200);
        }),
      );
      final timeoutResp = await timeoutService.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'slow.png',
      );
      expect(timeoutResp.status, WasteDetectionStatus.timeout);
      expect(timeoutResp.isBackendUnavailable, isTrue);

      // 2. Network error (ClientException)
      final offlineService = WasteDetectionService(
        httpClient: MockClient(
          (_) async => throw http.ClientException('Connection refused'),
        ),
      );
      final offlineResp = await offlineService.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'offline.png',
      );
      expect(offlineResp.status, WasteDetectionStatus.backendUnavailable);

      // 3. HTTP 500 error
      final serverErrService = WasteDetectionService(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'detail': {'message': 'Internal vision error'},
            }),
            500,
          ),
        ),
      );
      final errResp = await serverErrService.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'err.png',
      );
      expect(errResp.status, WasteDetectionStatus.error);
      expect(errResp.message, 'Internal vision error');

      // 4. Invalid JSON schema
      final invalidJsonService = WasteDetectionService(
        httpClient: MockClient((_) async => http.Response('{"foo": "bar"}', 200)),
      );
      final invalidResp = await invalidJsonService.analyzeWasteImage(
        imageBytes: _valid1x1Png,
        fileName: 'bad.png',
      );
      expect(invalidResp.status, WasteDetectionStatus.error);
    });
  });

  group('ScanController & Widget Integration Tests', () {
    test('Prevents duplicate concurrent scan requests and maps modelNotConfigured stage',
        () async {
      final completer = Completer<WasteDetectionResponse>();
      final client = _FakeDetectionClient(handler: () => completer.future);
      final controller = ScanController(detectionClient: client);

      controller.setCapturedPhoto(bytes: _valid1x1Png, fileName: 'item.png');
      final firstScan = controller.scanSelectedMaterial();
      expect(controller.isScanning, isTrue);

      final duplicate = await controller.scanSelectedMaterial();
      expect(duplicate, isNull);
      expect(client.callCount, 1);

      completer.complete(
        const WasteDetectionResponse(
          status: WasteDetectionStatus.modelNotConfigured,
          message: 'AI model is not configured yet.',
          expectedWeightsPath: 'ai_vision/models/best.pt',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/vision/detect',
        ),
      );
      await firstScan;
      expect(controller.stage, ScanStage.modelNotConfigured);

      controller.removeImage();
      expect(controller.hasImage, isFalse);
      expect(controller.stage, ScanStage.empty);
    });

    testWidgets(
        'Shows status strip & model-not-configured message cleanly when backend weights are missing',
        (WidgetTester tester) async {
      final fakePicker = _FakeImagePicker(
        fileToReturn: _MemoryXFile(_valid1x1Png, name: 'plastic.png'),
      );
      final client = _FakeDetectionClient(
        visionStatus: const VisionModelStatus(
          configured: false,
          weightsPresent: false,
          runtimeAvailable: false,
          modelPath: 'ai_vision/models/best.pt',
          modelName: 'best.pt',
          expectedClasses: ['plastic', 'metal'],
          message: 'AI model is not configured yet.',
        ),
        fixedResponse: const WasteDetectionResponse(
          status: WasteDetectionStatus.modelNotConfigured,
          message: 'AI model is not configured yet.',
          expectedWeightsPath: 'ai_vision/models/best.pt',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/vision/detect',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ScanScreen(detectionClient: client, imagePicker: fakePicker),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('AI model is not configured yet'), findsOneWidget);

      await tester.ensureVisible(find.text('Select Image from Gallery'));
      await tester.tap(find.text('Select Image from Gallery'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Analyze Material'));
      await tester.tap(find.text('Analyze Material'));
      await tester.pumpAndSettle();

      expect(find.text('AI model is not configured yet'), findsWidgets);
      expect(
        find.text('Install trained weights at: ai_vision/models/best.pt'),
        findsOneWidget,
      );
    });

    testWidgets(
        'Multiple detections render bounding boxes and interactive detection switching on ScanResultScreen',
        (WidgetTester tester) async {
      final fakePicker = _FakeImagePicker(
        fileToReturn: _MemoryXFile(_valid1x1Png, name: 'mixed.png'),
      );
      final client = _FakeDetectionClient(
        fixedResponse: const WasteDetectionResponse(
          status: WasteDetectionStatus.success,
          message: 'Detected 2 items',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/vision/detect',
          result: WasteDetectionResult(
            detectedMaterial: 'Plastic',
            categoryId: 'plastic',
            categoryName: 'Plastic',
            confidence: 0.91,
            modelVersion: 'best.pt',
            imageWidth: 640,
            imageHeight: 480,
            detections: [
              DetectedWasteObject(
                classId: 0,
                className: 'plastic',
                confidence: 0.91,
                bbox: DetectionBoundingBox(x1: 100, y1: 120, x2: 300, y2: 350),
              ),
              DetectedWasteObject(
                classId: 3,
                className: 'metal',
                confidence: 0.78,
                bbox: DetectionBoundingBox(x1: 360, y1: 140, x2: 520, y2: 360),
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ScanScreen(detectionClient: client, imagePicker: fakePicker),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Select Image from Gallery'));
      await tester.tap(find.text('Select Image from Gallery'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Analyze Material'));
      await tester.tap(find.text('Analyze Material'));
      await tester.pumpAndSettle();

      expect(find.byType(ScanResultScreen), findsOneWidget);
      expect(find.byType(DetectionBoundingBoxOverlay), findsOneWidget);
      expect(find.text('Detected Objects: 2'), findsOneWidget);
      expect(find.text('All Detected Objects (2)'), findsOneWidget);
      expect(find.text('91.0%'), findsWidgets);
      expect(find.text('Bounding Box: (100, 120) → (300, 350)'), findsOneWidget);

      // Tap second detection item in list -> updates selected box & confidence
      await tester.ensureVisible(find.text('Metals'));
      await tester.tap(find.text('Metals'));
      await tester.pumpAndSettle();

      expect(find.text('78.0%'), findsWidgets);
      expect(find.text('Bounding Box: (360, 140) → (520, 360)'), findsOneWidget);

      // Scan Another Item resets cleanly
      await tester.ensureVisible(find.text('Scan Another Item'));
      await tester.tap(find.text('Scan Another Item'));
      await tester.pumpAndSettle();
      expect(find.text('Ready to Scan a Waste Item'), findsOneWidget);
    });

    testWidgets('No-detection result renders clear 0-object state without fake labels',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ScanResultScreen(
            imageBytes: _valid1x1Png,
            result: const WasteDetectionResult(
              detectedMaterial: 'No Waste Detected',
              categoryId: 'none',
              categoryName: 'No Detections',
              confidence: null,
              detections: [],
              imageWidth: 640,
              imageHeight: 480,
              modelVersion: 'best.pt',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Detected Objects: 0'), findsOneWidget);
      expect(find.text('No Waste Objects Detected'), findsOneWidget);
      expect(find.text('Scan Another Item'), findsOneWidget);
    });

    testWidgets('Handles gallery cancellation and permission denial gracefully',
        (WidgetTester tester) async {
      final client = _FakeDetectionClient(
        fixedResponse: const WasteDetectionResponse(
          status: WasteDetectionStatus.backendUnavailable,
          message: 'Offline',
          endpointUrl: 'http://127.0.0.1:8000/api/v1/vision/detect',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ScanScreen(
            key: const ValueKey('cancelled_scan'),
            detectionClient: client,
            imagePicker: _FakeImagePicker(fileToReturn: null),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Select Image from Gallery'));
      await tester.tap(find.text('Select Image from Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Image selection cancelled.'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ScanScreen(
            key: const ValueKey('denied_scan'),
            detectionClient: client,
            imagePicker: _FakeImagePicker(
              exceptionToThrow: PlatformException(
                code: 'photo_access_denied',
                message: 'Permission denied',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Select Image from Gallery'));
      await tester.tap(find.text('Select Image from Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Unable to Complete Scan'), findsOneWidget);
      expect(find.textContaining('Gallery permission denied'), findsOneWidget);
    });

    testWidgets(
        'Camera waste-scanning guide & instructions render cleanly without overflow on narrow mobile and Chrome web viewports',
        (WidgetTester tester) async {
      final viewports = <String, Size>{
        'Narrow Mobile (320x568)': const Size(320, 568),
        'Chrome Desktop Web (1280x800)': const Size(1280, 800),
      };

      for (final entry in viewports.entries) {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;

        FlutterErrorDetails? capturedError;
        final originalOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          capturedError = details;
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: CameraPreviewPanel(
                  previewOverride: Container(color: Colors.black87),
                  onPhotoCaptured: (_, _) {},
                  onFallbackToGallery: () {},
                  onCloseCamera: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        FlutterError.onError = originalOnError;
        expect(
          capturedError,
          isNull,
          reason:
              'Overflow on ${entry.key}: ${capturedError?.exceptionAsString()}',
        );
        expect(find.text('Place one waste item inside the frame.'), findsOneWidget);
        expect(
          find.text('Avoid cluttered backgrounds for better recognition.'),
          findsOneWidget,
        );

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });

    testWidgets(
        'ScanResultScreen allows user override of AI prediction and manual selection on 0 detections',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ScanResultScreen(
            result: WasteDetectionResult(
              detectedMaterial: 'Glass',
              categoryId: 'glass',
              categoryName: 'Glass',
              confidence: 0.62,
              isRecyclable: true,
              modelVersion: 'best.pt',
              scanId: 'scan-override-1',
              detections: [
                DetectedWasteObject(
                  classId: 2,
                  className: 'glass',
                  confidence: 0.62,
                  bbox: DetectionBoundingBox(x1: 10, y1: 10, x2: 100, y2: 120),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI Confidence (Estimate)'), findsOneWidget);
      expect(
        find.textContaining('AI confidence scores are model estimates'),
        findsOneWidget,
      );
      expect(find.text('Model: best.pt'), findsOneWidget);

      await tester.ensureVisible(find.text('Change'));
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Plastic'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Plastic'));
      await tester.pumpAndSettle();

      expect(find.text('User corrected (AI predicted: Glass)'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ScanResultScreen(
            result: WasteDetectionResult(
              detectedMaterial: 'No Waste Detected',
              categoryId: 'none',
              categoryName: 'No Detections',
              confidence: null,
              detections: [],
              modelVersion: 'best.pt',
              scanId: 'scan-empty-1',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Waste Objects Detected'), findsOneWidget);
      expect(find.text('Confirm Material & Estimate Value'), findsNothing);

      await tester.ensureVisible(
        find.widgetWithText(ChoiceChip, 'Paper & Cardboard'),
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Paper & Cardboard'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm Material & Estimate Value'), findsOneWidget);
      expect(find.text('Post Scrap from Scan'), findsOneWidget);
    });
  });
}
