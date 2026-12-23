import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Availability status returned when initializing speech recognition.
class VoiceAvailability {
  final bool available;
  final bool permissionDenied;
  final String? errorMessage;

  const VoiceAvailability({
    required this.available,
    this.permissionDenied = false,
    this.errorMessage,
  });
}

/// Honest runtime inspection of offline STT support across English, Hindi, and Marathi.
class SpeechOfflineCapabilityReport {
  final String platformLabel;
  final bool speechEngineAvailable;
  final bool trueOfflineEngineCapable;
  final Map<String, bool> localeDetected;
  final String advisoryMessage;

  const SpeechOfflineCapabilityReport({
    required this.platformLabel,
    required this.speechEngineAvailable,
    required this.trueOfflineEngineCapable,
    required this.localeDetected,
    required this.advisoryMessage,
  });
}

/// Interface for platform speech-to-text and text-to-speech services.
abstract class VoiceAssistantClient {
  Future<VoiceAvailability> initializeSpeech({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  });

  Future<bool> startListening({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  });

  Future<void> stopListening();

  void setTtsHandlers({
    VoidCallback? onStart,
    VoidCallback? onComplete,
    void Function(String error)? onError,
  });

  Future<bool> speak({
    required String text,
    required String localeId,
  });

  Future<void> stopSpeaking();

  void dispose();
}

/// Optional interface for offline STT capability inspection and strict on-device capture.
abstract class OfflineCapableVoiceClient implements VoiceAssistantClient {
  Future<SpeechOfflineCapabilityReport> inspectOfflineCapabilities();

  Future<bool> startListeningOfflineOnly({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  });
}

/// Real device/browser implementation backed by `speech_to_text` and `flutter_tts`.
class DeviceVoiceAssistantService implements OfflineCapableVoiceClient {
  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _speechInitialized = false;

  String get _platformLabel {
    if (kIsWeb) return 'Web Browser';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.windows => 'Windows Desktop',
      TargetPlatform.linux => 'Linux Desktop',
      TargetPlatform.macOS => 'macOS',
      _ => 'Unknown Platform',
    };
  }

  @override
  Future<VoiceAvailability> initializeSpeech({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    try {
      final available = await _speech.initialize(
        onStatus: onStatus,
        onError: (err) => onError?.call(err.errorMsg),
      );
      _speechInitialized = available;
      if (!available) {
        final hasPerm = await _speech.hasPermission;
        if (!hasPerm) {
          return const VoiceAvailability(
            available: false,
            permissionDenied: true,
            errorMessage:
                'Microphone permission denied. Allow mic access in browser or device settings.',
          );
        }
        return VoiceAvailability(
          available: false,
          errorMessage: kIsWeb
              ? 'Speech recognition is unavailable in this browser context (requires Chrome/Edge Web Speech API on HTTPS or localhost).'
              : 'Speech recognition service is unavailable on this device.',
        );
      }
      return const VoiceAvailability(available: true);
    } on MissingPluginException {
      return const VoiceAvailability(
        available: false,
        errorMessage: 'Speech recognition is not supported on this platform.',
      );
    } catch (e) {
      final msg = e.toString().toLowerCase();
      final denied = msg.contains('permission') || msg.contains('not-allowed');
      return VoiceAvailability(
        available: false,
        permissionDenied: denied,
        errorMessage: denied
            ? 'Microphone permission denied. Please grant mic access and retry.'
            : 'Could not initialize speech recognition.',
      );
    }
  }

  @override
  Future<SpeechOfflineCapabilityReport> inspectOfflineCapabilities() async {
    if (kIsWeb) {
      return SpeechOfflineCapabilityReport(
        platformLabel: _platformLabel,
        speechEngineAvailable: _speechInitialized,
        trueOfflineEngineCapable: false,
        localeDetected: const {
          'en_IN': false,
          'hi_IN': false,
          'mr_IN': false,
        },
        advisoryMessage:
            'Browser Web Speech API uses cloud servers and does not support true offline speech recognition. '
            'Strict offline mode uses manual text entry & quick commands so audio is never uploaded.',
      );
    }

    if (!_speechInitialized) {
      final init = await initializeSpeech();
      if (!init.available) {
        return SpeechOfflineCapabilityReport(
          platformLabel: _platformLabel,
          speechEngineAvailable: false,
          trueOfflineEngineCapable: false,
          localeDetected: const {
            'en_IN': false,
            'hi_IN': false,
            'mr_IN': false,
          },
          advisoryMessage: init.errorMessage ??
              'Speech recognizer unavailable on $_platformLabel. Use manual text entry.',
        );
      }
    }

    try {
      final locales = await _speech.locales();
      final normalized = locales
          .map((l) => l.localeId.replaceAll('-', '_').toLowerCase())
          .toSet();
      bool hasLocale(String prefix) =>
          normalized.any((id) => id == prefix || id.startsWith('${prefix.split('_').first}_'));

      final localeStatus = <String, bool>{
        'en_IN': hasLocale('en_in'),
        'hi_IN': hasLocale('hi_in'),
        'mr_IN': hasLocale('mr_in'),
      };

      final isAndroid = defaultTargetPlatform == TargetPlatform.android;
      final isIos = defaultTargetPlatform == TargetPlatform.iOS;
      final canOnDevice = isAndroid || isIos;

      return SpeechOfflineCapabilityReport(
        platformLabel: _platformLabel,
        speechEngineAvailable: true,
        trueOfflineEngineCapable: canOnDevice,
        localeDetected: localeStatus,
        advisoryMessage: isAndroid
            ? 'Android supports on-device STT (onDevice=true) only for offline packs installed in Google Speech Services '
              '(Settings > Languages / Offline Speech Recognition). Uninstalled languages fall back safely to manual text input.'
            : isIos
                ? 'iOS supports on-device dictation when the language keyboard/dictation pack is downloaded.'
                : 'Desktop OS speech engines rarely include offline Hindi/Marathi packs; manual text entry is always ready.',
      );
    } catch (_) {
      return SpeechOfflineCapabilityReport(
        platformLabel: _platformLabel,
        speechEngineAvailable: _speechInitialized,
        trueOfflineEngineCapable: false,
        localeDetected: const {
          'en_IN': false,
          'hi_IN': false,
          'mr_IN': false,
        },
        advisoryMessage:
            'Unable to enumerate local speech language packs on $_platformLabel; use text fallback if mic recognition fails offline.',
      );
    }
  }

  @override
  Future<bool> startListening({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  }) =>
      _startListeningInternal(
        localeId: localeId,
        onDeviceOnly: false,
        onResult: onResult,
      );

  @override
  Future<bool> startListeningOfflineOnly({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  }) =>
      _startListeningInternal(
        localeId: localeId,
        onDeviceOnly: true,
        onResult: onResult,
      );

  Future<bool> _startListeningInternal({
    required String localeId,
    required bool onDeviceOnly,
    required void Function(String recognizedWords, bool finalResult) onResult,
  }) async {
    if (!_speechInitialized) return false;
    if (onDeviceOnly && kIsWeb) {
      // Never upload audio silently over cloud Web Speech API when strict offline mode is requested.
      return false;
    }
    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          onDevice: onDeviceOnly,
          listenMode: ListenMode.confirmation,
        ),
        onResult: (result) {
          onResult(result.recognizedWords, result.finalResult);
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stopListening() async {
    try {
      await _speech.stop();
    } catch (_) {}
  }

  @override
  void setTtsHandlers({
    VoidCallback? onStart,
    VoidCallback? onComplete,
    void Function(String error)? onError,
  }) {
    _tts.setStartHandler(() => onStart?.call());
    _tts.setCompletionHandler(() => onComplete?.call());
    _tts.setCancelHandler(() => onComplete?.call());
    _tts.setErrorHandler((msg) => onError?.call(msg.toString()));
  }

  String _normalizeForSpeech(String raw, String localeId) {
    var cleaned = raw
        .replaceAll(RegExp(r'\*\*|\*|`|#'), '')
        .replaceAll('•', ', ')
        .replaceAll('—', ', ')
        .replaceAll('\n\n', '. ')
        .replaceAll('\n', '. ');
    if (localeId.startsWith('en')) {
      cleaned = cleaned
          .replaceAll('₹', 'rupees ')
          .replaceAll(RegExp(r'\bINR\b'), 'rupees')
          .replaceAll(RegExp(r'\bkg\b', caseSensitive: false), 'kilograms');
    } else if (localeId.startsWith('hi') || localeId.startsWith('mr')) {
      cleaned = cleaned.replaceAll('₹', 'रुपये ');
    }
    return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  @override
  Future<bool> speak({
    required String text,
    required String localeId,
  }) async {
    final normalized = _normalizeForSpeech(text, localeId);
    if (normalized.isEmpty) return false;
    try {
      await _tts.stop();
      try {
        await _tts.awaitSpeakCompletion(true);
      } catch (_) {}
      await _tts.setLanguage(localeId);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.setSpeechRate(kIsWeb ? 0.92 : 0.48);
      final res = await _tts.speak(normalized);
      return res == 1 || res == null;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    try {
      _speech.stop();
    } catch (_) {}
    try {
      _tts.stop();
    } catch (_) {}
  }
}
