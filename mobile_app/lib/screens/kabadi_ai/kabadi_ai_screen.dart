import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/offline_voice_store.dart';
import '../../services/voice_assistant_service.dart';
import '../../services/voice_command_parser.dart';
import '../../widgets/responsive_layout.dart';

class _ChatMessage {
  final String text;
  final bool isUser;
  final String? sourceLabel;
  final List<String> citations;
  final bool isError;
  final String? retryQuestion;

  const _ChatMessage({
    required this.text,
    required this.isUser,
    this.sourceLabel,
    this.citations = const [],
    this.isError = false,
    this.retryQuestion,
  });
}

/// Interactive Kabadi AI Recycling & Offline-First Multilingual Collector Business Assistant.
///
/// Preserves existing RAG + offline recycling Q&A across all roles while unlocking
/// Marathi, Hindi, and English voice/text business operations, persistent local queue,
/// offline capability inspection, and idempotent PostgreSQL synchronization for collectors.
class KabadiAIScreen extends StatefulWidget {
  final http.Client? httpClient;
  final VoiceAssistantClient? voiceClient;
  final Future<String?> Function(String localeId)? onVoiceCapture;
  final Future<void> Function(String text, String localeCode)? onSpeakReply;

  const KabadiAIScreen({
    super.key,
    this.httpClient,
    this.voiceClient,
    this.onVoiceCapture,
    this.onSpeakReply,
  });

  @override
  State<KabadiAIScreen> createState() => _KabadiAIScreenState();
}

class _KabadiAIScreenState extends State<KabadiAIScreen> {
  static const Map<String, String> _languages = {
    'en': 'English',
    'hi': 'हिन्दी',
    'mr': 'मराठी',
    'auto': 'Auto',
  };

  static const Map<String, List<String>> _quickPromptsByLang = {
    'en': [
      'Hello, what can you do?',
      'How to prepare plastic bottles?',
      'What is ScrapDNA?',
      'How can a household schedule a scrap pickup?',
    ],
    'hi': [
      'नमस्ते, आप क्या मदद कर सकते हैं?',
      'प्लास्टिक की बोतलें कैसे तैयार करें?',
      'ई-कचरे में क्या आता है?',
      'कांच को सुरक्षित कैसे अलग करें?',
    ],
    'mr': [
      'नमस्कार, तुम्ही काय मदत करू शकता?',
      'प्लास्टिक बाटल्या कशा तयार कराव्यात?',
      'ई-कचऱ्यात काय येते?',
      'काच सुरक्षितपणे कशी वेगळी करावी?',
    ],
  };

  static const Map<String, List<String>> _collectorPromptsByLang = {
    'en': [
      'Record 10 kg plastic collection',
      'Sell 5 kg paper for 75 rupees',
      'Record 50 rupees transport expense',
      'Show my available plastic inventory',
    ],
    'hi': [
      'आज 10 किलो प्लास्टिक जमा किया',
      '5 किलो कागज 75 रुपए में बेचा',
      'आज का परिवहन खर्च 50 रुपये दर्ज करो',
      'मेरा प्लास्टिक स्टॉक कितना है?',
    ],
    'mr': [
      'आज १० किलो प्लास्टिक जमा केले',
      '५ किलो कागद ७५ रुपये विकला',
      'आजचा खर्च ५० रुपये नोंदवा',
      'माझ्याकडे किती प्लास्टिक शिल्लक आहे?',
    ],
  };

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final http.Client _client;
  late final bool _ownsClient;
  late final VoiceAssistantClient _voice;
  late final bool _ownsVoice;

  bool _backendStatusChecked = false;
  bool _backendOnline = false;
  bool _llmConfigured = false;
  String? _activeProvider;
  String? _activeModel;
  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isSending = false;
  bool _isSyncing = false;
  bool _isDisposed = false;
  bool _autoSpeakEnabled = false;
  bool _strictOfflineMic = false;
  String? _voiceNotice;
  String _selectedLanguage = 'auto';
  String _resolvedSpeechLang = 'en';
  int _mobileSectionIndex = 0; // 0 = Assistant, 1 = Offline Queue & Stock

  // Offline-first collector state
  ParsedVoiceCommand? _pendingConfirmation;
  List<QueuedVoiceOperation> _queue = [];
  OfflineBusinessSnapshot _bizSnapshot = const OfflineBusinessSnapshot();

  static const Map<String, String> _localeCodes = {
    'en': 'en-IN',
    'hi': 'hi-IN',
    'mr': 'mr-IN',
  };

  bool get _isCollectorMode {
    final role = AuthService.instance.currentUser?.role;
    return AuthService.instance.isAuthenticated &&
        (role == UserRole.kabadiwala || role == UserRole.admin);
  }

  String? get _currentUserId => AuthService.instance.currentUser?.id;

  final List<_ChatMessage> _messages = [
    const _ChatMessage(
      isUser: false,
      sourceLabel: 'Kabadi AI Assistant',
      text: 'Namaste! Ask recycling questions in English, Hindi, or Marathi — or use collector voice commands to record collections, sales, expenses, and check your inventory even offline.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.httpClient != null) {
      _client = widget.httpClient!;
      _ownsClient = false;
    } else {
      _client = http.Client();
      _ownsClient = true;
    }
    if (widget.voiceClient != null) {
      _voice = widget.voiceClient!;
      _ownsVoice = false;
    } else {
      _voice = DeviceVoiceAssistantService();
      _ownsVoice = true;
    }
    _voice.setTtsHandlers(
      onStart: () {
        if (mounted && !_isDisposed) setState(() => _isSpeaking = true);
      },
      onComplete: () {
        if (mounted && !_isDisposed) setState(() => _isSpeaking = false);
      },
      onError: (err) {
        if (!mounted || _isDisposed) return;
        setState(() {
          _isSpeaking = false;
          _voiceNotice = 'Speech playback error: $err';
        });
      },
    );
    _initScreen();
  }

  Future<void> _initScreen() async {
    if (_isCollectorMode && _currentUserId != null) {
      await _loadOfflineState();
    }
    await _checkBackendStatus();
  }

  Future<void> _loadOfflineState() async {
    final uid = _currentUserId;
    if (uid == null) return;
    final loadedQueue = await OfflineVoiceStore.instance.loadQueue(uid);
    final snapshot = await OfflineVoiceStore.instance.loadBusinessSnapshot(uid);
    if (!mounted || _isDisposed) return;
    setState(() {
      _queue = loadedQueue;
      _bizSnapshot = snapshot;
    });
  }

  @override
  void dispose() {
    _isDisposed = true;
    _voice.setTtsHandlers();
    _inputController.dispose();
    _scrollController.dispose();
    if (_ownsVoice) {
      _voice.dispose();
    } else {
      _voice.stopListening();
      _voice.stopSpeaking();
    }
    if (_ownsClient) {
      _client.close();
    }
    super.dispose();
  }

  Future<void> _inspectSpeechCapabilities() async {
    final voice = _voice;
    SpeechOfflineCapabilityReport report;
    if (voice is OfflineCapableVoiceClient) {
      report = await voice.inspectOfflineCapabilities();
    } else {
      report = const SpeechOfflineCapabilityReport(
        platformLabel: 'Test / Custom Voice Client',
        speechEngineAvailable: true,
        trueOfflineEngineCapable: false,
        localeDetected: {'en_IN': true, 'hi_IN': true, 'mr_IN': true},
        advisoryMessage: 'Custom voice client active.',
      );
    }
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Offline Speech & Language Status'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Platform: ${report.platformLabel}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'On-Device Offline STT Capable: ${report.trueOfflineEngineCapable ? "Yes (with OS offline packs)" : "No (Use manual text fallback offline)"}',
                  style: TextStyle(
                    fontSize: AppTypography.of(ctx).secondary,
                  ),
                ),
                const SizedBox(height: 10),
                _localeRow(
                  'English (en-IN)',
                  report.localeDetected['en_IN'] == true,
                ),
                _localeRow(
                  'Hindi / हिन्दी (hi-IN)',
                  report.localeDetected['hi_IN'] == true,
                ),
                _localeRow(
                  'Marathi / मराठी (mr-IN)',
                  report.localeDetected['mr_IN'] == true,
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    report.advisoryMessage,
                    style: TextStyle(fontSize: AppTypography.of(ctx).secondary),
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _strictOfflineMic,
                  onChanged: (v) {
                    setDlgState(() => _strictOfflineMic = v);
                    if (mounted) setState(() => _strictOfflineMic = v);
                  },
                  title: Text(
                    'Strict Offline Mic Mode',
                    style: TextStyle(
                      fontSize: AppTypography.of(ctx).secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Require on-device STT and block cloud browser speech upload.',
                    style: TextStyle(fontSize: AppTypography.of(ctx).caption),
                  ),
                ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _localeRow(String label, bool detected) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            detected ? Icons.check_circle_outline : Icons.info_outline,
            size: 16,
            color: detected ? AppColors.primary : AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label: ${detected ? "Locale reported by device" : "Not confirmed on device"}',
              style: TextStyle(fontSize: AppTypography.of(context).secondary),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _stopSpeaking() async {
    await _voice.stopSpeaking();
    if (mounted) {
      setState(() => _isSpeaking = false);
    }
  }

  Future<void> _speakText(String text, {String? langCode}) async {
    final effectiveLang =
        langCode ??
        (_selectedLanguage == 'auto' ? _resolvedSpeechLang : _selectedLanguage);
    final locale = _localeCodes[effectiveLang] ?? 'en-IN';
    if (widget.onSpeakReply != null) {
      setState(() => _isSpeaking = true);
      try {
        await widget.onSpeakReply!(text, locale);
      } finally {
        if (mounted) setState(() => _isSpeaking = false);
      }
      return;
    }

    if (_isSpeaking) {
      await _stopSpeaking();
    }
    setState(() {
      _isSpeaking = true;
      _voiceNotice = null;
    });
    final ok = await _voice.speak(text: text, localeId: locale);
    if (!ok && mounted) {
      setState(() {
        _isSpeaking = false;
        _voiceNotice = 'Text-to-speech output is unavailable on this device.';
      });
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (_isListening) {
      await _voice.stopListening();
      if (mounted) setState(() => _isListening = false);
      return;
    }

    final effectiveLang = _selectedLanguage == 'auto'
        ? _resolvedSpeechLang
        : _selectedLanguage;
    final locale = (_localeCodes[effectiveLang] ?? 'en-IN').replaceAll(
      '-',
      '_',
    );

    if (widget.onVoiceCapture != null) {
      setState(() {
        _isListening = true;
        _voiceNotice = null;
      });
      final transcript = await widget.onVoiceCapture!(locale);
      if (!mounted) return;
      setState(() => _isListening = false);
      if (transcript != null && transcript.trim().isNotEmpty) {
        _inputController.text = transcript.trim();
        await _sendMessage(transcript.trim());
      }
      return;
    }

    if (_strictOfflineMic && kIsWeb) {
      setState(() {
        _voiceNotice = 'Strict Offline Mic is enabled: Browser Web Speech uses cloud servers, so mic upload is blocked. Use text entry below.';
      });
      return;
    }

    final availability = await _voice.initializeSpeech(
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _isListening = false);
        }
      },
      onError: (err) {
        if (!mounted) return;
        final lowered = err.toLowerCase();
        final isDenied =
            lowered.contains('permission') || lowered.contains('not-allowed');
        setState(() {
          _isListening = false;
          _voiceNotice = isDenied
              ? 'Microphone permission denied. Allow mic access to use voice input.'
              : 'Speech recognition unavailable ($err).';
        });
      },
    );

    if (!mounted) return;
    if (!availability.available) {
      final msg =
          availability.errorMessage ??
          'Microphone speech recognition is unavailable.';
      setState(() => _voiceNotice = msg);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }

    setState(() {
      _isListening = true;
      _voiceNotice = null;
    });

    final useOfflineOnly = _strictOfflineMic || (!_backendOnline && !kIsWeb);
    final voice = _voice;
    bool started;
    if (useOfflineOnly && voice is OfflineCapableVoiceClient) {
      started = await voice.startListeningOfflineOnly(
        localeId: locale,
        onResult: _onSpeechTranscript,
      );
      if (!started && mounted) {
        setState(() {
          _isListening = false;
          _voiceNotice =
              'Offline speech recognition pack is unavailable on this device/browser for $locale. Use text entry below.';
        });
        return;
      }
    } else {
      started = await _voice.startListening(
        localeId: locale,
        onResult: _onSpeechTranscript,
      );
    }

    if (!started && mounted) {
      setState(() {
        _isListening = false;
        _voiceNotice = 'Could not start microphone capture.';
      });
    }
  }

  void _onSpeechTranscript(String words, bool isFinal) {
    if (!mounted) return;
    _inputController.text = words;
    if (isFinal && words.trim().isNotEmpty) {
      setState(() => _isListening = false);
      _sendMessage(words.trim());
    }
  }

  Future<void> _checkBackendStatus() async {
    try {
      final uri = AppConstants.apiV1Uri('/kabadi-ai/status');
      final resp = await _client.get(uri).timeout(const Duration(seconds: 3));
      if (!mounted) return;
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          setState(() {
            _backendStatusChecked = true;
            _backendOnline = true;
            _llmConfigured = decoded['llm_configured'] == true;
            _activeProvider = decoded['active_provider'] as String?;
            _activeModel = decoded['active_model'] as String?;
          });
          if (_isCollectorMode && _currentUserId != null) {
            await _syncPendingQueue(silent: true);
            try {
              final snap = await OfflineVoiceStore.instance.refreshFromServer(
                _currentUserId!,
              );
              if (mounted) setState(() => _bizSnapshot = snap);
            } catch (_) {}
          }
          return;
        }
      }
    } catch (_) {
      // Backend offline or unreachable
    }
    if (mounted) {
      setState(() {
        _backendStatusChecked = true;
        _backendOnline = false;
        _llmConfigured = false;
        _activeProvider = null;
        _activeModel = null;
      });
    }
  }

  Future<void> _syncPendingQueue({bool silent = false}) async {
    final uid = _currentUserId;
    if (uid == null || _isSyncing) return;
    final pendingCount = _queue
        .where((e) => e.syncStatus == 'pending' || e.syncStatus == 'failed')
        .length;
    if (pendingCount == 0) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pending operations to synchronize.'),
          ),
        );
      }
      return;
    }

    setState(() => _isSyncing = true);
    try {
      final updated = await OfflineVoiceStore.instance.synchronizeQueue(uid);
      final snap = await OfflineVoiceStore.instance.loadBusinessSnapshot(uid);
      if (!mounted) return;
      setState(() {
        _queue = updated;
        _bizSnapshot = snap;
        _isSyncing = false;
        _backendOnline = true;
      });
      if (!silent) {
        final failed = updated.where((e) => e.syncStatus == 'failed').length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failed == 0
                  ? 'Synchronized queued records to PostgreSQL server.'
                  : 'Sync finished with $failed item(s) requiring correction.',
            ),
            backgroundColor: failed == 0
                ? AppColors.primary
                : AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSyncing = false);
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Server unreachable; records stay safely queued locally. ($e)',
            ),
          ),
        );
      }
    }
  }

  Future<void> _commitPendingConfirmation(ParsedVoiceCommand cmd) async {
    final uid = _currentUserId;
    if (uid == null) return;
    if (!cmd.isReadyToCommit) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Complete missing fields first: ${cmd.missingFields.join(", ")}',
          ),
        ),
      );
      return;
    }

    final op = await OfflineVoiceStore.instance.enqueueCommand(
      userId: uid,
      command: cmd,
    );
    var syncedToServer = false;
    String? syncError;
    if (_backendOnline) {
      try {
        final updated = await OfflineVoiceStore.instance.synchronizeQueue(uid);
        final match = updated.firstWhere(
          (e) => e.clientOperationId == op.clientOperationId,
          orElse: () => op,
        );
        syncedToServer = match.syncStatus == 'synced';
        syncError = match.errorDetail;
        if (mounted) {
          final snap = await OfflineVoiceStore.instance.loadBusinessSnapshot(
            uid,
          );
          setState(() {
            _queue = updated;
            _bizSnapshot = snap;
          });
        }
      } catch (_) {
        syncedToServer = false;
      }
    } else {
      final loaded = await OfflineVoiceStore.instance.loadQueue(uid);
      if (mounted) setState(() => _queue = loaded);
    }

    if (!mounted) return;
    String responseText;
    String sourceLabel;
    if (syncedToServer) {
      responseText = VoiceFeedbackFormatter.formatWriteOutcome(
        cmd: cmd,
        syncedToServer: true,
      );
      sourceLabel = 'Saved to PostgreSQL Server';
    } else if (syncError != null) {
      responseText =
          'Could not save to server: $syncError. Correct the failed entry in Offline Queue and retry.';
      sourceLabel = 'Sync Validation Error (Saved in Queue)';
    } else {
      responseText = VoiceFeedbackFormatter.formatWriteOutcome(
        cmd: cmd,
        syncedToServer: false,
      );
      sourceLabel = 'Queued Locally (Pending Sync)';
    }

    setState(() {
      _pendingConfirmation = null;
      _resolvedSpeechLang = cmd.language;
      _messages.add(
        _ChatMessage(
          text: responseText,
          isUser: false,
          sourceLabel: sourceLabel,
        ),
      );
    });
    if (_autoSpeakEnabled) {
      await _speakText(responseText, langCode: cmd.language);
    }
    _scrollToBottom();
  }

  String _answerOfflineOrLiveQuery(ParsedVoiceCommand cmd) {
    final lang = cmd.language;
    final stock = OfflineVoiceStore.instance.computeEffectiveStock(
      snapshot: _bizSnapshot.dashboard,
      queue: _queue,
    );
    final pendingCount = _queue.where((e) => e.syncStatus != 'synced').length;

    if (cmd.intent == VoiceCommandIntent.queryInventory) {
      final mat = cmd.materialCategory;
      if (mat != null) {
        final s = stock[mat];
        final serverQty = s?.serverQty ?? 0.0;
        final pendingDelta = s?.pendingDelta ?? 0.0;
        final total = serverQty + pendingDelta;
        final label = VoiceFeedbackFormatter.materialLabel(mat, lang);
        final pendingNote = pendingDelta != 0
            ? (lang == 'mr'
                  ? ' (त्यात ${pendingDelta.toStringAsFixed(1)} किलो सिंक बाकी)'
                  : lang == 'hi'
                  ? ' (जिसमें ${pendingDelta.toStringAsFixed(1)} किलो सिंक बाकी है)'
                  : ' (includes ${pendingDelta.toStringAsFixed(1)} kg pending local sync)')
            : '';
        if (lang == 'mr') {
          return 'तुमच्याकडे ${total.toStringAsFixed(1)} किलो $label शिल्लक आहे$pendingNote.';
        }
        if (lang == 'hi') {
          return 'आपके पास ${total.toStringAsFixed(1)} किलो $label स्टॉक उपलब्ध है$pendingNote।';
        }
        return 'Available $label inventory: ${total.toStringAsFixed(1)} kg$pendingNote.';
      }
      if (stock.isEmpty) {
        return lang == 'mr'
            ? 'सध्या नोंदवलेला माल साठा रिकामा आहे.'
            : lang == 'hi'
            ? 'फ़िलहाल स्टॉक शून्य है।'
            : 'No available inventory recorded yet.';
      }
      final lines = stock.entries
          .map(
            (e) =>
                '• ${VoiceFeedbackFormatter.materialLabel(e.key, lang)}: ${(e.value.serverQty + e.value.pendingDelta).toStringAsFixed(1)} kg',
          )
          .join('\n');
      return '${lang == 'mr'
          ? 'उपलब्ध साठा:'
          : lang == 'hi'
          ? 'उपलब्ध स्टॉक:'
          : 'Available Stock:'}\n$lines';
    }

    if (cmd.intent == VoiceCommandIntent.querySummary) {
      final d = _bizSnapshot.dashboard;
      if (d == null) {
        return 'Local Queue: $pendingCount pending operation(s). Connect online to refresh full revenue & expense summary.';
      }
      return 'Business Summary (Last Synced Snapshot + $pendingCount Pending Local):\n'
          '• Available Stock: ${d.availableInventoryKg} kg\n'
          '• Sales Revenue: ₹${d.salesRevenueInr}\n'
          '• Operating Expenses: ₹${d.operatingExpensesInr}\n'
          '• Net Profit: ₹${d.netProfitInr}\n'
          '• Receivables: ₹${d.receivableBalanceInr}';
    }

    // Customer lookup
    if (_bizSnapshot.contacts.isEmpty) {
      return 'No cached customer/buyer contacts yet. Connect online once to sync contacts.';
    }
    final list = _bizSnapshot.contacts
        .take(5)
        .map(
          (c) =>
              '• ${c.name} (${c.contactType}) — Receivable ₹${c.receivableBalance}',
        )
        .join('\n');
    return 'Cached Customers & Buyers:\n$list';
  }

  List<Map<String, String>> _recentHistoryPayload() {
    final conversational =
        (_messages.length > 1 ? _messages.sublist(1) : const <_ChatMessage>[])
            .where((m) => !m.isError)
            .toList();
    final tail = conversational.length > 12
        ? conversational.sublist(conversational.length - 12)
        : conversational;
    return tail
        .map(
          (m) => {
            'role': m.isUser ? 'user' : 'assistant',
            'content': m.text.length > 1200
                ? m.text.substring(0, 1200)
                : m.text,
          },
        )
        .toList();
  }

  void _resetConversation() {
    if (_isSending) return;
    setState(() {
      _pendingConfirmation = null;
      _messages
        ..clear()
        ..add(
          const _ChatMessage(
            isUser: false,
            sourceLabel: 'Kabadi AI Assistant',
            text: 'Namaste! Ask recycling or KabadiSetu questions in English, Hindi, or Marathi — or use collector voice commands to record collections, sales, expenses, and check your inventory even offline.',
          ),
        );
    });
  }

  Future<void> _sendMessage([String? presetText, bool isRetry = false]) async {
    final text = (presetText ?? _inputController.text).trim();
    if (text.isEmpty || _isSending) return;

    if (presetText == null) {
      _inputController.clear();
    }

    final parsed = VoiceCommandParser.parse(
      text,
      selectedLanguage: _selectedLanguage,
    );
    var effectiveLang = parsed.language;

    // For collector business write or read intents, handle cleanly without calling external LLM
    if (_isCollectorMode && parsed.intent != VoiceCommandIntent.recyclingQa) {
      setState(() {
        _resolvedSpeechLang = effectiveLang;
        if (!isRetry) {
          _messages.add(_ChatMessage(text: text, isUser: true));
        }
      });

      if (parsed.isWriteOperation) {
        setState(() {
          _pendingConfirmation = parsed;
          _messages.add(
            _ChatMessage(
              isUser: false,
              sourceLabel: 'Review & Confirm Entry',
              text: parsed.missingFields.isEmpty
                  ? 'Command recognized (${parsed.intent.name.toUpperCase()}). Verify or edit details below before saving.'
                  : 'Need a few missing details (${parsed.missingFields.join(", ")}). Complete or correct them in the confirmation card below.',
            ),
          );
        });
        _scrollToBottom();
        return;
      }

      // Business read query (inventory / summary / customer)
      if (_backendOnline && _currentUserId != null) {
        try {
          final fresh = await OfflineVoiceStore.instance.refreshFromServer(
            _currentUserId!,
          );
          if (mounted) setState(() => _bizSnapshot = fresh);
        } catch (_) {}
      }
      final answer = _answerOfflineOrLiveQuery(parsed);
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMessage(
            text: answer,
            isUser: false,
            sourceLabel: _backendOnline
                ? 'Collector Business Assistant (Live + Local Queue)'
                : 'Collector Business Assistant (Offline Snapshot)',
          ),
        );
      });
      if (_autoSpeakEnabled) {
        await _speakText(answer, langCode: effectiveLang);
      }
      _scrollToBottom();
      return;
    }

    // Conversational / Q&A path
    final historyPayload = _recentHistoryPayload();
    setState(() {
      _isSending = true;
      _resolvedSpeechLang = effectiveLang;
      if (!isRetry) {
        _messages.add(_ChatMessage(text: text, isUser: true));
      }
    });
    _scrollToBottom();

    String reply = _buildCuratedGuidance(text, effectiveLang);
    String sourceLabel = 'Offline Cached Guide (No Internet Connection)';
    List<String> citations = const [];
    bool isError = false;
    String? retryQuestion;

    if (_backendOnline) {
      try {
        final uri = AppConstants.apiV1Uri('/kabadi-ai/ask');
        final resp = await _client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'question': text,
                'language': _selectedLanguage,
                'history': historyPayload,
              }),
            )
            .timeout(AppConstants.apiTimeout);
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          if (decoded is Map<String, dynamic> && decoded['answer'] is String) {
            reply = decoded['answer'] as String;
            final respLang = decoded['language'] as String?;
            if (respLang != null && _localeCodes.containsKey(respLang)) {
              effectiveLang = respLang;
            }
            final llmReady = decoded['llm_configured'] == true;
            final providerName =
                (decoded['provider'] as String?) ?? _activeProvider;
            final modelName = (decoded['model'] as String?) ?? _activeModel;
            final mode = decoded['mode'] as String?;
            if (llmReady) {
              final modelSuffix = modelName != null ? ' $modelName' : '';
              sourceLabel =
                  'Kabadi AI (${(providerName ?? 'LLM').toUpperCase()}$modelSuffix • ${effectiveLang.toUpperCase()})';
            } else if (mode == 'retrieval_fallback') {
              sourceLabel =
                  'Kabadi AI Retrieval Fallback (Upstream LLM unavailable)';
            } else {
              sourceLabel =
                  'Kabadi AI Retrieval Guide (LLM key not configured)';
            }
            final rawCites = decoded['citations'];
            if (rawCites is List) {
              citations = rawCites
                  .whereType<Map<String, dynamic>>()
                  .map((c) => '${c['title'] ?? ''} [${c['source'] ?? ''}]')
                  .where((s) => s.trim().isNotEmpty)
                  .toList();
            }
          }
        } else if (resp.statusCode == 429) {
          reply = 'Rate limit reached for Kabadi AI requests. Please wait a moment and retry.';
          sourceLabel = 'Kabadi AI Rate Limit (HTTP 429)';
          isError = true;
          retryQuestion = text;
        } else {
          reply =
              'Kabadi AI returned HTTP ${resp.statusCode}. Check connection or tap Retry.';
          sourceLabel = 'Kabadi AI Request Failed';
          isError = true;
          retryQuestion = text;
        }
      } catch (_) {
        reply = 'Unable to reach the Kabadi AI backend right now (request timed out or network interrupted). Tap Retry to try again.';
        sourceLabel = 'Connection Error';
        isError = true;
        retryQuestion = text;
      }
    }

    if (!mounted) return;
    setState(() {
      _isSending = false;
      _resolvedSpeechLang = effectiveLang;
      _messages.add(
        _ChatMessage(
          text: reply,
          isUser: false,
          sourceLabel: sourceLabel,
          citations: citations,
          isError: isError,
          retryQuestion: retryQuestion,
        ),
      );
    });

    if (_autoSpeakEnabled && !isError) {
      await _speakText(reply, langCode: effectiveLang);
    }
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _buildCuratedGuidance(String question, String lang) {
    final q = question.toLowerCase();

    if (lang == 'hi') {
      if (q.contains('plastic') ||
          q.contains('प्लास्टिक') ||
          q.contains('बोतल')) {
        return 'प्लास्टिक तैयारी गाइड:\n'
            '1. बोतल से तरल पूरी तरह खाली करके हल्का धो लें।\n'
            '2. जगह बचाने के लिए बोतलों को दबाकर चपटा करें।\n'
            '3. गीले कचरे से अलग सूखा रखें; साफ PET और HDPE प्लास्टिक रीसाइक्लिंग में आसानी से बिकता है।';
      }
      if (q.contains('e-waste') ||
          q.contains('ई-कचरा') ||
          q.contains('ई-कचरे') ||
          q.contains('बैटरी') ||
          q.contains('फोन')) {
        return 'ई-कचरा प्रबंधन गाइड:\n'
            '• पुराने फोन, चार्जर, केबल, सर्किट बोर्ड और बैटरियां कभी सामान्य कूड़ेदान में न फेंकें।\n'
            '• इन्हें सूखे डिब्बे में सुरक्षित रखकर केवल अधिकृत ई-वेस्ट रीसायकलर को दें।';
      }
      if (q.contains('paper') ||
          q.contains('कागज') ||
          q.contains('गत्ता') ||
          q.contains('गीला')) {
        return 'कागज और गत्ता गाइड:\n'
            '• सूखे अखबार, किताबें और गत्ता समतल रखकर बेचें।\n'
            '• खाने या तेल से सना गीला कागज साफ कागज के साथ रीसायकल नहीं हो सकता।';
      }
      if (q.contains('glass') || q.contains('कांच')) {
        return 'कांच सुरक्षा गाइड:\n'
            '• बोतलों को धोकर धातु का ढक्कन अलग करें; टूटा कांच मोटे अखबार में लपेटकर लेबल करें।';
      }
      return 'सामान्य कचरा छंटाई टिप (ऑफलाइन):\n'
          'सूखा रीसायकल योग्य कचरा (प्लास्टिक, कागज, धातु, कांच), गीला जैविक कचरा और ई-कचरा अलग रखें।\n\n'
          '(नोट: ऐप अभी ऑफलाइन है। लाइव संवादात्मक AI के लिए बैकएंड कनेक्शन और API कुंजी आवश्यक है।)';
    }

    if (lang == 'mr') {
      if (q.contains('plastic') ||
          q.contains('प्लास्टिक') ||
          q.contains('बाटल्या')) {
        return 'प्लास्टिक तयारी मार्गदर्शक:\n'
            '1. बाटलीतील द्रव पूर्णपणे रिकामा करून हलके धुवा.\n'
            '2. जागा वाचवण्यासाठी बाटल्या चिरडून ठेवा.\n'
            '3. ओल्या कचऱ्यापासून वेगळे व कोरडे ठेवा; स्वच्छ PET व HDPE प्लास्टिकला चांगला दर मिळतो.';
      }
      if (q.contains('e-waste') ||
          q.contains('ई-कचरा') ||
          q.contains('ई-कचऱ्यात') ||
          q.contains('बॅटरी') ||
          q.contains('मोबाईल')) {
        return 'ई-कचरा हाताळणी मार्गदर्शक:\n'
            '• जुने मोबाईल, चार्जर, केबल्स, सर्किट बोर्ड आणि बॅटरी सामान्य कचऱ्यात टाकू नका.\n'
            '• त्या कोरड्या ठेवून अधिकृत ई-वेस्ट रीसायकलरकडेच सुपूर्द करा.';
      }
      if (q.contains('paper') ||
          q.contains('कागद') ||
          q.contains('पुठ्ठा') ||
          q.contains('ओला')) {
        return 'कागद व पुठ्ठा मार्गदर्शक:\n'
            '• जुनी वर्तमानपत्रे, वह्या आणि पुठ्ठा कोरडा व सपाट ठेवा.\n'
            '• ओला किंवा तेलकट कागद स्वच्छ कागदात मिसळू नका.';
      }
      if (q.contains('glass') || q.contains('काच')) {
        return 'काच सुरक्षा मार्गदर्शक:\n'
            '• बाटल्या धुवून झाकणे वेगळी करा; तुटलेली काच जाड वर्तमानपत्रात गुंडाळून स्पष्ट लेबल लावा.';
      }
      return 'कचरा वर्गीकरण सूचना (ऑफलाइन):\n'
          'सुक्या पुनर्वापरयोग्य वस्तू (प्लास्टिक, कागद, धातू, काच), ओला कचरा आणि ई-कचरा वेगळे ठेवा.\n\n'
          '(टीप: अ‍ॅप सध्या ऑफलाइन आहे. लाइव्ह संवादात्मक AI साठी बॅकएंड कनेक्शन व API की आवश्यक आहे.)';
    }

    if (q.contains('plastic') || q.contains('bottle') || q.contains('pet')) {
      return 'Plastic Prep Guide:\n'
          '1. Empty liquids completely and give a quick rinse.\n'
          '2. Crush or flatten bottles to save storage space.\n'
          '3. Keep dry and separate from food waste; clean PET (#1) and HDPE (#2) containers are widely accepted by local kabadiwalas.';
    }
    if (q.contains('e-waste') ||
        q.contains('ewaste') ||
        q.contains('battery') ||
        q.contains('phone') ||
        q.contains('charger') ||
        q.contains('electronic')) {
      return 'E-Waste Handling Guide:\n'
          '• Includes phones, chargers, cables, circuit boards, small appliances, and batteries.\n'
          '• Never throw batteries or electronics into wet/regular household bins.\n'
          '• Store separately in a dry box and hand over only to authorized e-waste collectors.';
    }
    if (q.contains('paper') ||
        q.contains('cardboard') ||
        q.contains('newspaper') ||
        q.contains('wet')) {
      return 'Paper & Cardboard Guide:\n'
          '• Dry newspapers, notebooks, and flattened corrugated boxes are high-demand recyclables.\n'
          '• Heavily food-soiled, greasy, or wet paper cannot be recycled with clean paper pulp — keep dry recyclables away from kitchen waste.';
    }
    if (q.contains('glass')) {
      return 'Glass Safety & Sorting:\n'
          '• Rinse jars and bottles and remove metal caps separately.\n'
          '• Wrap cracked or broken glass inside thick newspaper and label it clearly to protect waste handlers.';
    }
    if (q.contains('metal') ||
        q.contains('aluminium') ||
        q.contains('aluminum') ||
        q.contains('copper') ||
        q.contains('iron')) {
      return 'Scrap Metals Guide:\n'
          '• Aluminium beverage cans, steel/tin cans, copper wiring, and scrap iron are highly recyclable.\n'
          '• Rinse food cans thoroughly and keep insulated wires or mixed alloys grouped cleanly for accurate weighing.';
    }
    if (q.contains('organic') ||
        q.contains('food') ||
        q.contains('wet waste') ||
        q.contains('compost')) {
      return 'Organic / Wet Waste Guide:\n'
          '• Vegetable peels, tea leaves, and garden trimmings belong in green/wet bins or home compost.\n'
          '• Keeping wet waste separate prevents contamination of recyclable paper, plastic, and cardboard.';
    }

    return 'Offline Recycling & Segregation Tip:\n'
        'Separate household waste into Dry Recyclables (Plastic, Paper, Metals, Glass), Wet/Organic Waste, and E-Waste. Keep dry items clean and uncontaminated before handing them to a recycler.\n\n'
        '(Note: The assistant is currently offline. Reconnect to the backend with a configured LLM key for interactive conversational AI.)';
  }

  Future<void> _openEditQueuedDialog(QueuedVoiceOperation op) async {
    final qtyCtrl = TextEditingController(text: op.quantity ?? '');
    final amtCtrl = TextEditingController(text: op.amount ?? '');
    final matCtrl = TextEditingController(
      text: op.materialCategory ?? 'plastic',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Correct Queued ${op.operationType.toUpperCase()}',
        maxWidth: 440,
        disposeOnUnmount: [qtyCtrl, amtCtrl, matCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (op.operationType == 'collection' ||
                op.operationType == 'sale' ||
                op.operationType == 'purchase') ...[
              TextField(
                controller: matCtrl,
                decoration: const InputDecoration(
                  labelText: 'Material (plastic, paper, metal, glass)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Quantity (${op.unit})',
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (op.operationType != 'collection')
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount (₹)'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () async {
              final uid = _currentUserId;
              if (uid == null) return;
              final updated = op.copyWith(
                materialCategory: matCtrl.text.trim().isEmpty
                    ? op.materialCategory
                    : matCtrl.text.trim().toLowerCase(),
                quantity: qtyCtrl.text.trim().isEmpty
                    ? op.quantity
                    : qtyCtrl.text.trim(),
                amount: amtCtrl.text.trim().isEmpty
                    ? op.amount
                    : amtCtrl.text.trim(),
              );
              await OfflineVoiceStore.instance.updateQueuedOperation(
                uid,
                updated,
              );
              await _loadOfflineState();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save Fix'),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmationCard(ParsedVoiceCommand cmd) {
    final mat = cmd.materialCategory ?? 'plastic';
    final qty = cmd.quantity ?? '';
    final amt = cmd.amount ?? cmd.ratePerUnit ?? '';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.primary, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fact_check_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Confirm ${cmd.intent.name.toUpperCase()} (${cmd.language.toUpperCase()})',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: AppTypography.of(context).body,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss confirmation',
                onPressed: () => setState(() => _pendingConfirmation = null),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          if (cmd.missingFields.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Text(
                'Missing required info: ${cmd.missingFields.join(", ")}',
                style: TextStyle(
                  color: AppColors.error,
                  fontSize: AppTypography.of(context).secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (cmd.intent == VoiceCommandIntent.collection ||
                  cmd.intent == VoiceCommandIntent.sale ||
                  cmd.intent == VoiceCommandIntent.purchase) ...[
                SizedBox(
                  width: 145,
                  child: DropdownButtonFormField<String>(
                    initialValue:
                        const [
                          'plastic',
                          'paper',
                          'metal',
                          'glass',
                          'e_waste',
                          'organic',
                        ].contains(mat)
                        ? mat
                        : 'plastic',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Material',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'plastic',
                        child: Text('Plastic'),
                      ),
                      DropdownMenuItem(value: 'paper', child: Text('Paper')),
                      DropdownMenuItem(value: 'metal', child: Text('Metal')),
                      DropdownMenuItem(value: 'glass', child: Text('Glass')),
                      DropdownMenuItem(
                        value: 'e_waste',
                        child: Text('E-Waste'),
                      ),
                      DropdownMenuItem(
                        value: 'organic',
                        child: Text('Organic'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      final newMissing = List<String>.from(cmd.missingFields)
                        ..remove('material_category');
                      setState(
                        () => _pendingConfirmation = cmd.copyWith(
                          materialCategory: v,
                          missingFields: newMissing,
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: 125,
                  child: TextFormField(
                    key: ValueKey('qty_${cmd.rawText}'),
                    initialValue: qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Qty (${cmd.unit})',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final parsedQty = double.tryParse(v.trim());
                      final newMissing = List<String>.from(cmd.missingFields);
                      if (parsedQty != null && parsedQty > 0) {
                        newMissing.remove('quantity');
                      } else if (!newMissing.contains('quantity')) {
                        newMissing.add('quantity');
                      }
                      setState(() {
                        _pendingConfirmation = cmd.copyWith(
                          quantity: parsedQty != null
                              ? parsedQty.toStringAsFixed(3)
                              : '',
                          missingFields: newMissing,
                        );
                      });
                    },
                  ),
                ),
              ],
              if (cmd.intent != VoiceCommandIntent.collection)
                SizedBox(
                  width: 135,
                  child: TextFormField(
                    key: ValueKey('amt_${cmd.rawText}'),
                    initialValue: amt,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Total ₹',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final parsedAmt = double.tryParse(v.trim());
                      final newMissing = List<String>.from(cmd.missingFields);
                      if (parsedAmt != null && parsedAmt > 0) {
                        newMissing.remove('total_amount_or_rate');
                        newMissing.remove('amount');
                      }
                      _pendingConfirmation = cmd.copyWith(
                        amount: parsedAmt != null
                            ? parsedAmt.toStringAsFixed(2)
                            : null,
                        missingFields: newMissing,
                      );
                    },
                  ),
                ),
              SizedBox(
                width: 135,
                child: DropdownButtonFormField<String>(
                  initialValue: cmd.paymentMode,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Payment',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    DropdownMenuItem(
                      value: 'bank_transfer',
                      child: Text('Bank'),
                    ),
                    DropdownMenuItem(value: 'credit', child: Text('Credit')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(
                        () =>
                            _pendingConfirmation = cmd.copyWith(paymentMode: v),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: () {
                  final latest = _pendingConfirmation;
                  if (latest != null) _commitPendingConfirmation(latest);
                },
                icon: Icon(
                  _backendOnline
                      ? Icons.cloud_upload_outlined
                      : Icons.save_outlined,
                  size: 17,
                ),
                label: Text(
                  _backendOnline ? 'Confirm & Save' : 'Queue Locally (Offline)',
                ),
              ),
              OutlinedButton(
                style: AdaptiveButtonStyles.inlineOutlined,
                onPressed: () => setState(() => _pendingConfirmation = null),
                child: const Text('Discard'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineQueueAndStockPanel() {
    final pendingCount = _queue.where((e) => e.syncStatus == 'pending').length;
    final failedCount = _queue.where((e) => e.syncStatus == 'failed').length;
    final stock = OfflineVoiceStore.instance.computeEffectiveStock(
      snapshot: _bizSnapshot.dashboard,
      queue: _queue,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Offline Sync & Stock',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: _isSyncing
                    ? null
                    : () => _syncPendingQueue(silent: false),
                icon: Icon(
                  _isSyncing ? Icons.hourglass_top : Icons.sync_rounded,
                  size: 16,
                ),
                label: Text(_isSyncing ? 'Syncing...' : 'Sync Now'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text('Pending: $pendingCount'),
              ),
              if (failedCount > 0)
                Chip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: AppColors.error.withValues(alpha: 0.12),
                  label: Text('Failed: $failedCount'),
                ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(_backendOnline ? 'Server Online' : 'Offline Cache'),
              ),
            ],
          ),
          const Divider(height: 20),
          Text(
            'Effective Stock (Server Snapshot + Pending Local)',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: AppTypography.of(context).secondary,
            ),
          ),
          const SizedBox(height: 6),
          if (stock.isEmpty)
            Text(
              'No stock cached yet.',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            )
          else
            ...stock.entries.map((e) {
              final total = e.value.serverQty + e.value.pendingDelta;
              final delta = e.value.pendingDelta;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      e.key.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                    Text(
                      '${total.toStringAsFixed(1)} kg${delta != 0 ? " (${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)} pending)" : ""}',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                      ),
                    ),
                  ],
                ),
              );
            }),
          const Divider(height: 20),
          Text(
            'Local Operation Queue',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: AppTypography.of(context).secondary,
            ),
          ),
          const SizedBox(height: 6),
          if (_queue.isEmpty)
            Text(
              'Queue is empty. Voice records sync idempotently when connected.',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            )
          else
            ..._queue.reversed.take(10).map((op) {
              final isSynced = op.syncStatus == 'synced';
              final isFailed = op.syncStatus == 'failed';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceVariant.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isFailed ? AppColors.error : AppColors.borderLight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${op.operationType.toUpperCase()} ${op.materialCategory ?? ""} ${op.quantity ?? ""} ${op.amount != null ? "₹${op.amount}" : ""}'
                                .trim(),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: AppTypography.of(context).secondary,
                            ),
                          ),
                        ),
                        Text(
                          op.syncStatus.toUpperCase(),
                          style: TextStyle(
                            fontSize: AppTypography.of(context).statusChip,
                            fontWeight: FontWeight.bold,
                            color: isSynced
                                ? const Color(0xFF1B5E20)
                                : (isFailed
                                      ? AppColors.error
                                      : const Color(0xFFE65100)),
                          ),
                        ),
                      ],
                    ),
                    if (op.errorDetail != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          op.errorDetail!,
                          style: TextStyle(
                            fontSize: AppTypography.of(context).caption,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    if (!isSynced)
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => _openEditQueuedDialog(op),
                            child: Text(
                              'Correct',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).buttonText,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final uid = _currentUserId;
                              if (uid != null) {
                                await OfflineVoiceStore.instance
                                    .removeQueuedOperation(
                                      uid,
                                      op.clientOperationId,
                                    );
                                await _loadOfflineState();
                              }
                            },
                            child: Text(
                              'Delete',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).buttonText,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAssistantColumn() {
    final prompts = _isCollectorMode
        ? (_collectorPromptsByLang[_selectedLanguage] ??
              _collectorPromptsByLang['en']!)
        : (_quickPromptsByLang[_selectedLanguage] ??
              _quickPromptsByLang['en']!);

    return Column(
      children: [
        // Honest status banner
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.secondaryLight,
              borderRadius: BorderRadius.circular(AppConstants.radiusMd),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _backendStatusChecked && _backendOnline
                        ? (_llmConfigured
                              ? (_activeProvider == null
                                    ? 'Backend reachable • Live OpenAI LLM + Document Retrieval active.'
                                    : 'Backend reachable • Live ${(_activeProvider ?? 'LLM').toUpperCase()}${_activeModel != null ? ' ($_activeModel)' : ''} + Document Retrieval active.')
                              : 'Backend reachable • Curated Recycling Guide (OpenAI LLM chat pending) — No live LLM API key configured.')
                        : 'Offline Mode Active — Local voice business queue & recycling guide ready without internet.',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        if (_isListening || _isSending || _isSpeaking || _voiceNotice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: (_isListening || _isSending || _isSpeaking)
                    ? AppColors.primary.withValues(alpha: 0.08)
                    : AppColors.warningContainer,
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
                border: Border.all(
                  color: (_isListening || _isSending || _isSpeaking)
                      ? AppColors.primary.withValues(alpha: 0.35)
                      : AppColors.warning.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  if (_isSending)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  else
                    Icon(
                      _isListening
                          ? Icons.mic_rounded
                          : (_isSpeaking
                                ? Icons.volume_up_rounded
                                : Icons.info_outline_rounded),
                      size: 16,
                      color: (_isListening || _isSpeaking)
                          ? AppColors.primary
                          : AppColors.warning,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isListening
                          ? 'Listening (${_languages[_selectedLanguage]})...'
                          : (_isSending
                                ? 'Processing question (${_languages[_resolvedSpeechLang]})...'
                                : (_isSpeaking
                                      ? 'Speaking response (${_languages[_resolvedSpeechLang]})...'
                                      : _voiceNotice!)),
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (_isListening)
                    TextButton(
                      onPressed: _toggleVoiceInput,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Stop'),
                    )
                  else if (_isSpeaking)
                    TextButton(
                      onPressed: _stopSpeaking,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Stop'),
                    )
                  else if (!_isSending && _voiceNotice != null)
                    IconButton(
                      iconSize: 20,
                      tooltip: 'Dismiss voice alert',
                      onPressed: () => setState(() => _voiceNotice = null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
            ),
          ),

        // Multilingual selector (EN / HI / MR)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(
            children: [
              const Icon(
                Icons.translate_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _languages.entries.map((entry) {
                      final selected = _selectedLanguage == entry.key;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(entry.value),
                          selected: selected,
                          onSelected: (_) {
                            setState(() {
                              _selectedLanguage = entry.key;
                              if (entry.key != 'auto') {
                                _resolvedSpeechLang = entry.key;
                              }
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Quick suggestion chips
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: prompts.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final prompt = prompts[index];
              return ActionChip(
                label: Text(
                  prompt,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                backgroundColor: Colors.white,
                side: const BorderSide(color: AppColors.border),
                onPressed: () => _sendMessage(prompt),
              );
            },
          ),
        ),

        // Message list
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.all(16),
            itemCount: _messages.length + (_isSending ? 1 : 0),
            itemBuilder: (context, index) {
              if (_isSending && index == _messages.length) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.borderLight),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Kabadi AI is thinking...',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final msg = _messages[index];
              final bubbleBg = msg.isUser
                  ? AppColors.primary
                  : (msg.isError
                        ? AppColors.error.withValues(alpha: 0.06)
                        : Colors.white);
              final bubbleBorder = msg.isUser
                  ? null
                  : Border.all(
                      color: msg.isError
                          ? AppColors.error.withValues(alpha: 0.45)
                          : AppColors.borderLight,
                    );

              return Align(
                alignment: msg.isUser
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 560),
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: bubbleBg,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(msg.isUser ? 16 : 4),
                      bottomRight: Radius.circular(msg.isUser ? 4 : 16),
                    ),
                    border: bubbleBorder,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (msg.isUser) ...[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.person_outline_rounded,
                              size: 14,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'You',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).statusChip,
                                fontWeight: FontWeight.bold,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ] else if (msg.sourceLabel != null) ...[
                        Row(
                          children: [
                            Icon(
                              msg.isError
                                  ? Icons.error_outline_rounded
                                  : Icons.auto_awesome_rounded,
                              size: 14,
                              color: msg.isError
                                  ? AppColors.error
                                  : AppColors.primary,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                msg.sourceLabel!,
                                style: TextStyle(
                                  fontSize: AppTypography.of(context)
                                      .statusChip,
                                  fontWeight: FontWeight.bold,
                                  color: msg.isError
                                      ? AppColors.error
                                      : AppColors.primary,
                                ),
                              ),
                            ),
                            if (!msg.isError)
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                tooltip: _isSpeaking
                                    ? 'Stop speaking'
                                    : 'Speak response',
                                icon: Icon(
                                  _isSpeaking
                                      ? Icons.stop_circle_outlined
                                      : Icons.volume_up_outlined,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                onPressed: _isSpeaking
                                    ? _stopSpeaking
                                    : () => _speakText(msg.text),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                      ],
                      Text(
                        msg.text,
                        style: TextStyle(
                          fontSize: AppTypography.of(context).body,
                          color: msg.isUser
                              ? Colors.white
                              : AppColors.textPrimary,
                          height: 1.4,
                        ),
                      ),
                      if (msg.isError && msg.retryQuestion != null) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: _isSending
                              ? null
                              : () => _sendMessage(msg.retryQuestion, true),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Retry'),
                        ),
                      ],
                      if (msg.citations.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: msg.citations
                              .map(
                                (cite) => Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    cite,
                                    style: TextStyle(
                                      fontSize: AppTypography.of(context)
                                          .statusChip,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        if (_pendingConfirmation != null)
          _buildConfirmationCard(_pendingConfirmation!),

        // Input bar
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.borderLight)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  decoration: InputDecoration(
                    hintText: _isCollectorMode
                        ? 'Speak or type: "10 kg plastic collection" / "आज १० किलो..."'
                        : 'Ask about plastic, e-waste, paper, glass...',
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                onPressed: _toggleVoiceInput,
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: _isListening
                      ? AppColors.error
                      : AppColors.primary,
                ),
                tooltip: _isListening ? 'Stop voice input' : 'Voice input',
                icon: Icon(
                  _isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _isSending ? null : () => _sendMessage(),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                tooltip: 'Send message',
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _queue
        .where((e) => e.syncStatus == 'pending' || e.syncStatus == 'failed')
        .length;

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          _isCollectorMode ? 'Kabadi AI Voice Hub' : 'Kabadi AI Advisor',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Start new conversation',
            onPressed: _isSending ? null : _resetConversation,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          if (_isCollectorMode)
            IconButton(
              tooltip: 'Offline Speech & Language Status',
              onPressed: _inspectSpeechCapabilities,
              icon: const Icon(Icons.settings_voice_outlined),
            ),
          IconButton(
            tooltip: _autoSpeakEnabled
                ? 'Disable automatic voice output'
                : 'Enable automatic voice output',
            icon: Icon(
              _autoSpeakEnabled
                  ? Icons.volume_up_rounded
                  : Icons.volume_off_outlined,
            ),
            onPressed: () {
              setState(() => _autoSpeakEnabled = !_autoSpeakEnabled);
              if (!_autoSpeakEnabled) {
                _stopSpeaking();
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsivePageContainer(
          desktopMaxWidth: _isCollectorMode ? 1320 : 1120,
          padding: EdgeInsets.zero,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = _isCollectorMode && constraints.maxWidth >= 960;
              if (isWide) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(
                              AppConstants.radiusMd,
                            ),
                            border: Border.all(color: AppColors.borderLight),
                          ),
                          child: _buildAssistantColumn(),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 2,
                        child: SingleChildScrollView(
                          child: _buildOfflineQueueAndStockPanel(),
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (_isCollectorMode) {
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: SegmentedButton<int>(
                        segments: [
                          const ButtonSegment<int>(
                            value: 0,
                            icon: Icon(Icons.mic_rounded, size: 16),
                            label: Text('Voice Assistant'),
                          ),
                          ButtonSegment<int>(
                            value: 1,
                            icon: const Icon(Icons.sync_rounded, size: 16),
                            label: Text('Queue ($pendingCount) & Stock'),
                          ),
                        ],
                        selected: {_mobileSectionIndex},
                        onSelectionChanged: (sel) =>
                            setState(() => _mobileSectionIndex = sel.first),
                      ),
                    ),
                    Expanded(
                      child: _mobileSectionIndex == 0
                          ? _buildAssistantColumn()
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: _buildOfflineQueueAndStockPanel(),
                            ),
                    ),
                  ],
                );
              }

              return _buildAssistantColumn();
            },
          ),
        ),
      ),
      ),
    );
  }
}
