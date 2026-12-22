import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// Supported image formats and constraints for waste scanning.
class WasteImageConstraints {
  WasteImageConstraints._();

  static const int maxFileSizeBytes = 10 * 1024 * 1024; // 10 MB
  static const List<String> allowedExtensions = ['jpg', 'jpeg', 'png', 'webp'];
  static const String supportedFormatsLabel = 'JPG, JPEG, PNG, WEBP';
  static const String maxSizeLabel = '10 MB';
}

/// Validated in-memory waste image ready for preview and upload.
class PickedWasteImage {
  final Uint8List bytes;
  final String fileName;
  final String format;

  const PickedWasteImage({
    required this.bytes,
    required this.fileName,
    required this.format,
  });

  int get sizeBytes => bytes.length;

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    final kb = sizeBytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }
}

/// Exception raised when image picking fails due to permissions or invalid files.
class WasteImageValidationException implements Exception {
  final String message;
  final bool isPermissionError;

  const WasteImageValidationException(
    this.message, {
    this.isPermissionError = false,
  });

  @override
  String toString() => message;
}

/// Service encapsulating cross-platform gallery selection and image validation.
class WasteImagePickerService {
  final ImagePicker _picker;

  WasteImagePickerService({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  /// Opens the device gallery and returns a validated [PickedWasteImage],
  /// or `null` if the user cancelled selection.
  ///
  /// Throws [WasteImageValidationException] on permission denial or invalid file/size.
  Future<PickedWasteImage?> pickFromGallery() async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 88,
      );

      if (file == null) return null;

      final bytes = await file.readAsBytes();
      final name = file.name.isNotEmpty ? file.name : 'gallery_waste.jpg';
      return validateImageBytes(bytes: bytes, fileName: name);
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      final denied = code.contains('access') ||
          code.contains('permission') ||
          code.contains('denied');
      throw WasteImageValidationException(
        denied
            ? 'Gallery permission denied. Allow photo access in device settings and retry.'
            : 'Unable to open gallery (${e.message ?? e.code}).',
        isPermissionError: denied,
      );
    } on WasteImageValidationException {
      rethrow;
    } catch (e) {
      throw WasteImageValidationException(
        'Could not read the selected image: $e',
      );
    }
  }

  /// Validates format (extension and/or image header bytes) and file size limits.
  PickedWasteImage validateImageBytes({
    required Uint8List bytes,
    required String fileName,
  }) {
    if (bytes.isEmpty) {
      throw const WasteImageValidationException(
        'The selected image is empty. Please choose a valid photo.',
      );
    }

    if (bytes.length > WasteImageConstraints.maxFileSizeBytes) {
      throw const WasteImageValidationException(
        'Image exceeds the 10 MB size limit. Please choose or capture a smaller photo.',
      );
    }

    final resolvedFormat = _detectFormat(bytes, fileName);
    if (resolvedFormat == null) {
      throw const WasteImageValidationException(
        'Unsupported image format. Supported formats: JPG, JPEG, PNG, and WEBP.',
      );
    }

    return PickedWasteImage(
      bytes: bytes,
      fileName: fileName,
      format: resolvedFormat.toUpperCase(),
    );
  }

  String? _detectFormat(Uint8List bytes, String fileName) {
    // Magic-byte inspection (works even when web blob filenames lack extensions)
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }

    // Fallback extension check if present
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < fileName.length - 1) {
      final ext = fileName.substring(dotIndex + 1).toLowerCase();
      if (WasteImageConstraints.allowedExtensions.contains(ext)) {
        return ext;
      }
    }

    return null;
  }
}
