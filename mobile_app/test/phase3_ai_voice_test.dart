import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/valuation_models.dart';
import 'package:mobile_app/models/waste_detection_result.dart';
import 'package:mobile_app/screens/kabadi_ai/kabadi_ai_screen.dart';
import 'package:mobile_app/screens/listings/waste_listings_screen.dart';
import 'package:mobile_app/screens/scan/scan_result_screen.dart';
import 'package:mobile_app/screens/valuation/valuation_screen.dart';
import 'package:mobile_app/services/valuation_service.dart';
import 'package:mobile_app/services/voice_assistant_service.dart';

class _FakeVoiceClient implements VoiceAssistantClient {
  VoiceAvailability availability;
  final List<String> listenedLocales = [];
  final List<String> spokenTexts = [];
  final List<String> spokenLocales = [];
  bool stopListeningCalled = false;
  bool stopSpeakingCalled = false;

  VoidCallback? _onStart;
  VoidCallback? _onComplete;
  void Function(String recognizedWords, bool finalResult)? _onResult;

  _FakeVoiceClient({
    this.availability = const VoiceAvailability(available: true),
  });

  @override
  Future<VoiceAvailability> initializeSpeech({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    return availability;
  }

  @override
  Future<bool> startListening({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  }) async {
    listenedLocales.add(localeId);
    _onResult = onResult;
    return true;
  }

  void emitTranscript(String words, {bool isFinal = true}) {
    _onResult?.call(words, isFinal);
  }

  @override
  Future<void> stopListening() async {
    stopListeningCalled = true;
  }

  @override
  void setTtsHandlers({
    VoidCallback? onStart,
    VoidCallback? onComplete,
    void Function(String error)? onError,
  }) {
    _onStart = onStart;
    _onComplete = onComplete;
  }

  @override
  Future<bool> speak({required String text, required String localeId}) async {
    spokenTexts.add(text);
    spokenLocales.add(localeId);
    _onStart?.call();
    return true;
  }

  void completeSpeaking() {
    _onComplete?.call();
  }

  @override
  Future<void> stopSpeaking() async {
    stopSpeakingCalled = true;
    _onComplete?.call();
  }

  @override
  void dispose() {}
}

void main() {
  group('Phase 3 Kabadi AI LLM Context & Multilingual Tests', () {
    testWidgets(
      'Displays live LLM provider status, sends history context, and switches languages',
      (WidgetTester tester) async {
        final List<Map<String, dynamic>> sentPayloads = [];
        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/kabadi-ai/status')) {
            return http.Response(
              jsonEncode({
                'module': 'Kabadi AI & Document Retrieval',
                'llm_configured': true,
                'active_provider': 'openai',
                'active_model': 'gpt-4o-mini',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/kabadi-ai/ask')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            sentPayloads.add(body);
            final lang = body['language'] as String? ?? 'en';
            return http.Response(
              jsonEncode({
                'answer': lang == 'hi'
                    ? 'प्लास्टिक बोतल धोकर रखें।'
                    : 'Rinse and dry PET bottles cleanly.',
                'mode': 'live_llm_rag',
                'llm_configured': true,
                'provider': 'openai',
                'model': 'gpt-4o-mini',
                'language': lang,
                'citations': [
                  {
                    'source': 'kabadisetu/guide/plastic',
                    'title': 'Plastic Prep',
                    'excerpt': 'Empty liquids',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: KabadiAIScreen(httpClient: mockHttp),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Live OPENAI (gpt-4o-mini) + Document Retrieval active.',
          ),
          findsOneWidget,
        );

        // First English turn
        await tester.enterText(find.byType(TextField), 'How to prep PET?');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Rinse and dry PET bottles cleanly.'),
          findsOneWidget,
        );

        // Switch to Hindi and send follow-up; history should carry turn 1
        await tester.tap(find.text('हिन्दी'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'बोतल दबाएं?');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        expect(sentPayloads.length, 2);
        expect(sentPayloads[1]['language'], 'hi');
        expect((sentPayloads[1]['history'] as List).length, 2);
      },
    );
  });

  group('Phase 3 Voice Assistant Tests', () {
    testWidgets(
      'Handles denied microphone permission and unavailable speech service gracefully',
      (WidgetTester tester) async {
        final deniedVoice = _FakeVoiceClient(
          availability: const VoiceAvailability(
            available: false,
            permissionDenied: true,
            errorMessage: 'Microphone permission denied. Allow mic access in browser or device settings.',
          ),
        );
        final offlineHttp = MockClient((_) async => http.Response('{}', 503));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: KabadiAIScreen(
              httpClient: offlineHttp,
              voiceClient: deniedVoice,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.mic_none_rounded));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Microphone permission denied'),
          findsWidgets,
        );
      },
    );

    testWidgets(
      'Supports start/stop listening, multilingual locale, speaking state, and stop TTS',
      (WidgetTester tester) async {
        final voice = _FakeVoiceClient();
        final offlineHttp = MockClient((_) async => http.Response('{}', 503));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: KabadiAIScreen(httpClient: offlineHttp, voiceClient: voice),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Marathi, start listening
        await tester.tap(find.text('मराठी'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.mic_none_rounded));
        await tester.pumpAndSettle();

        expect(voice.listenedLocales, ['mr_IN']);
        expect(find.textContaining('Listening (मराठी)...'), findsOneWidget);

        // Emit final Marathi voice transcript
        voice.emitTranscript(
          'प्लास्टिक बाटल्या कशा तयार कराव्यात?',
          isFinal: true,
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('प्लास्टिक तयारी मार्गदर्शक'),
          findsOneWidget,
        );

        // Trigger TTS on the Marathi reply, inspect active speaking indicator, and stop it
        await tester.tap(find.byIcon(Icons.volume_up_outlined).last);
        await tester.pump();
        expect(voice.spokenLocales.last, 'mr-IN');
        expect(
          find.textContaining('Speaking response (मराठी)...'),
          findsOneWidget,
        );

        await tester.tap(find.text('Stop'));
        await tester.pumpAndSettle();
        expect(voice.stopSpeakingCalled, isTrue);
        expect(find.textContaining('Speaking response'), findsNothing);
      },
    );

    testWidgets(
      'Shows processing indicator during async backend call with Auto language detection',
      (WidgetTester tester) async {
        final completer = Completer<http.Response>();
        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/kabadi-ai/status')) {
            return http.Response(
              jsonEncode({
                'module': 'Kabadi AI & Document Retrieval',
                'llm_configured': false,
              }),
              200,
            );
          }
          return completer.future;
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: KabadiAIScreen(httpClient: mockHttp),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ChoiceChip, 'Auto'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField),
          'प्लास्टिक बाटल्या कशा तयार कराव्यात?',
        );
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();

        expect(
          find.textContaining('Processing question (मराठी)...'),
          findsOneWidget,
        );

        completer.complete(
          http.Response(
            jsonEncode({
              'answer': 'बॉटल स्वच्छ धुवा.',
              'mode': 'retrieval_only',
              'llm_configured': false,
              'language': 'mr',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Processing question'), findsNothing);
        expect(find.textContaining('बॉटल स्वच्छ धुवा.'), findsOneWidget);
      },
    );

    testWidgets(
      'Handles provider failure with Retry recovery, missing credentials notice, and Reset Chat',
      (WidgetTester tester) async {
        var askAttempts = 0;
        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/kabadi-ai/status')) {
            return http.Response(
              jsonEncode({
                'module': 'Kabadi AI',
                'llm_configured': false,
                'mode': 'retrieval_only',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/kabadi-ai/ask')) {
            askAttempts += 1;
            if (askAttempts == 1) {
              return http.Response('{"detail":"Upstream error"}', 503);
            }
            return http.Response(
              jsonEncode({
                'answer': 'Recovered answer for ScrapDNA.',
                'mode': 'retrieval_only',
                'llm_configured': false,
                'language': 'en',
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: KabadiAIScreen(httpClient: mockHttp),
          ),
        );
        await tester.pumpAndSettle();

        // Honest notice when LLM credentials are missing
        expect(
          find.textContaining('No live LLM API key configured'),
          findsOneWidget,
        );

        await tester.enterText(find.byType(TextField), 'What is ScrapDNA?');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        // HTTP 503 surfaces error card + Retry CTA
        expect(find.textContaining('HTTP 503'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Recovered answer for ScrapDNA.'), findsOneWidget);

        // Start new conversation resets turns back to initial greeting
        await tester.tap(find.byTooltip('Start new conversation'));
        await tester.pumpAndSettle();
        expect(find.text('Recovered answer for ScrapDNA.'), findsNothing);
      },
    );

    testWidgets('Handles provider failure with Retry recovery, missing credentials notice, and Reset Chat',
        (WidgetTester tester) async {
      var askAttempts = 0;
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/kabadi-ai/status')) {
          return http.Response(
            jsonEncode({
              'module': 'Kabadi AI',
              'llm_configured': false,
              'mode': 'retrieval_only',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/kabadi-ai/ask')) {
          askAttempts += 1;
          if (askAttempts == 1) {
            return http.Response('{"detail":"Upstream error"}', 503);
          }
          return http.Response(
            jsonEncode({
              'answer': 'Recovered answer for ScrapDNA.',
              'mode': 'retrieval_only',
              'llm_configured': false,
              'language': 'en',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: KabadiAIScreen(httpClient: mockHttp),
        ),
      );
      await tester.pumpAndSettle();

      // Honest notice when LLM credentials are missing
      expect(find.textContaining('No live LLM API key configured'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'What is ScrapDNA?');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      // HTTP 503 surfaces error card + Retry CTA
      expect(find.textContaining('HTTP 503'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Recovered answer for ScrapDNA.'), findsOneWidget);

      // Start new conversation resets turns back to initial greeting
      await tester.tap(find.byTooltip('Start new conversation'));
      await tester.pumpAndSettle();
      expect(find.text('Recovered answer for ScrapDNA.'), findsNothing);
    });
  });

  group('Phase 3 Scan -> Valuation -> Listing Integration Tests', () {
    testWidgets(
      'ScanResult navigates to ValuationScreen with scanned material context',
      (WidgetTester tester) async {
        const result = WasteDetectionResult(
          detectedMaterial: 'Plastic',
          categoryId: 'plastic',
          categoryName: 'Plastic',
          confidence: 0.94,
          modelVersion: 'best.pt',
          scanId: 'scan-999',
          detections: [
            DetectedWasteObject(
              classId: 0,
              className: 'plastic',
              confidence: 0.94,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const ScanResultScreen(result: result),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.text('Confirm Material & Estimate Value'),
        );
        await tester.tap(find.text('Confirm Material & Estimate Value'));
        await tester.pumpAndSettle();

        expect(find.text('Scrap Valuation'), findsOneWidget);
        expect(
          find.textContaining('Pre-selected from scan: Plastic'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ValuationScreen matches ewaste category, calculates estimate, and opens prefilled WasteListingsScreen',
      (WidgetTester tester) async {
        final valClient = _MockValuationClient();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ValuationScreen(
              initialCategory: 'ewaste',
              initialMaterial: 'Electronic Waste',
              scanId: 'scan-ewaste-1',
              valuationClient: valClient,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Electronic Waste material should be auto-selected from YOLO ewaste class
        expect(
          find.textContaining('Electronic Waste (INR 55.00/kg)'),
          findsOneWidget,
        );

        await tester.enterText(find.byType(TextFormField), '3.2');
        await tester.ensureVisible(find.text('Calculate Value'));
        await tester.tap(find.text('Calculate Value'));
        await tester.pumpAndSettle();

        expect(find.text('INR 176.00'), findsOneWidget);
        expect(find.text('Save & Post Scrap Listing'), findsOneWidget);
        await tester.ensureVisible(find.text('Save & Post Scrap Listing'));
        await tester.tap(find.text('Save & Post Scrap Listing'));
        await tester.pumpAndSettle();

        expect(find.byType(WasteListingsScreen), findsOneWidget);
        final listingWidget = tester.widget<WasteListingsScreen>(
          find.byType(WasteListingsScreen),
        );
        expect(listingWidget.prefillCategory, 'Electronic Waste');
        expect(listingWidget.prefillWeightKg, 3.2);
        expect(listingWidget.prefillScanId, 'scan-ewaste-1');
      },
    );
  });
}

class _MockValuationClient implements ValuationClient {
  @override
  String get baseUrl => 'http://127.0.0.1:8001';

  @override
  Future<ValuationCatalogResponse> fetchMaterialsAndRates() async {
    return ValuationCatalogResponse(
      materials: const [
        ValuationMaterialOption(
          id: 'plastic',
          name: 'Plastic',
          categoryId: 'plastic',
          recyclable: true,
          ratePerKg: 24.0,
          currency: 'INR',
        ),
        ValuationMaterialOption(
          id: 'ewaste_pcb',
          name: 'Electronic Waste',
          categoryId: 'ewaste',
          recyclable: true,
          ratePerKg: 55.0,
          currency: 'INR',
        ),
      ],
      hasPricingConfigured: true,
      message: 'OK',
      endpointUrl: '$baseUrl/api/v1/valuation/rates',
    );
  }

  @override
  Future<ValuationCalculationResponse> calculateValuation({
    required ValuationMaterialOption material,
    required double quantityKg,
    QualityConditionOption? quality,
  }) async {
    final unit = material.ratePerKg ?? 24.0;
    return ValuationCalculationResponse(
      status: ValuationResponseStatus.success,
      message: 'Calculated',
      endpointUrl: '$baseUrl/api/v1/valuation/calculate',
      estimate: ValuationEstimate(
        materialName: material.name,
        quantityKg: quantityKg,
        ratePerKg: unit,
        estimatedTotal: quantityKg * unit,
        currency: 'INR',
        pricingSource: 'KabadiSetu Test Index',
      ),
    );
  }
}
