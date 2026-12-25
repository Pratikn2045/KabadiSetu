import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_colors.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/app_typography.dart';
import '../core/utils/page_transitions.dart';
import '../screens/kabadi_ai/kabadi_ai_screen.dart';
import '../services/auth_service.dart';

class _QuickChatMessage {
  final String text;
  final bool isUser;
  final bool isError;

  const _QuickChatMessage({
    required this.text,
    required this.isUser,
    this.isError = false,
  });
}

/// Global floating Kabadi AI quick launcher + expandable multi-turn chat panel.
///
/// Sits unobtrusively at bottom-right across all dashboard roles without cluttering
/// sidebars or blocking forms/navigation bars, while offering a one-click transition
/// to the full [KabadiAIScreen] (with voice/TTS support).
class FloatingKabadiAiLauncher extends StatefulWidget {
  final http.Client? httpClient;

  const FloatingKabadiAiLauncher({super.key, this.httpClient});

  @override
  State<FloatingKabadiAiLauncher> createState() =>
      _FloatingKabadiAiLauncherState();
}

class _FloatingKabadiAiLauncherState extends State<FloatingKabadiAiLauncher> {
  static const Map<String, String> _languages = {
    'auto': 'Auto',
    'en': 'EN',
    'hi': 'हिन्दी',
    'mr': 'मराठी',
  };

  static const List<String> _starterPrompts = [
    'What can you do?',
    'How do I schedule a scrap pickup?',
    'What is ScrapDNA?',
  ];

  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  late final http.Client _client;
  late final bool _ownsClient;

  bool _isOpen = false;
  bool _isSending = false;
  String _selectedLanguage = 'auto';
  final List<_QuickChatMessage> _messages = [];

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.httpClient == null;
    _client = widget.httpClient ?? http.Client();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    if (_ownsClient) {
      _client.close();
    }
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _inputCtrl.text).trim();
    if (text.isEmpty || _isSending) return;
    if (preset == null) {
      _inputCtrl.clear();
    }

    final history = _messages
        .where((m) => !m.isError)
        .map(
          (m) => {
            'role': m.isUser ? 'user' : 'assistant',
            'content': m.text,
          },
        )
        .toList();

    setState(() {
      _messages.add(_QuickChatMessage(text: text, isUser: true));
      _isSending = true;
    });
    _scrollToBottom();

    try {
      final headers = <String, String>{'Content-Type': 'application/json'};
      final token = AuthService.instance.accessToken;
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final resp = await _client
          .post(
            AppConstants.apiV1Uri('/kabadi-ai/ask'),
            headers: headers,
            body: jsonEncode({
              'question': text,
              'language': _selectedLanguage,
              'history': history,
            }),
          )
          .timeout(AppConstants.apiTimeout);

      if (!mounted) return;
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final reply = (data['answer'] ?? '').toString().trim();
        final errDetail = (data['error_detail'] ?? '').toString().trim();
        setState(() {
          _messages.add(
            _QuickChatMessage(
              text: reply.isNotEmpty
                  ? reply
                  : (errDetail.isNotEmpty
                      ? errDetail
                      : 'No response returned from assistant.'),
              isUser: false,
              isError: reply.isEmpty && errDetail.isNotEmpty,
            ),
          );
          _isSending = false;
        });
      } else {
        String detail = 'Assistant unavailable (HTTP ${resp.statusCode}).';
        try {
          final errData = jsonDecode(resp.body);
          if (errData is Map && errData['detail'] is String) {
            detail = errData['detail'] as String;
          }
        } catch (_) {}
        setState(() {
          _messages.add(
            _QuickChatMessage(text: detail, isUser: false, isError: true),
          );
          _isSending = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          const _QuickChatMessage(
            text:
                'Unable to reach Kabadi AI backend right now. Open Full Chat for offline guidance.',
            isUser: false,
            isError: true,
          ),
        );
        _isSending = false;
      });
    }
    _scrollToBottom();
  }

  void _openFullScreen() {
    setState(() => _isOpen = false);
    Navigator.of(context).push(
      PageTransitions.slideFadeRoute(
        KabadiAIScreen(httpClient: widget.httpClient),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isCompactWidth = size.width < 420;

    if (!_isOpen) {
      return Positioned(
        right: 16,
        bottom: 16,
        child: Semantics(
          button: true,
          label: 'Open Kabadi AI Assistant',
          child: Tooltip(
            message: 'Ask Kabadi AI (EN / HI / MR)',
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(28),
              color: AppColors.primary,
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () => setState(() => _isOpen = true),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isCompactWidth ? 14 : 18,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          color: AppColors.accent,
                          size: 20,
                        ),
                        if (!isCompactWidth) ...[
                          const SizedBox(width: 8),
                          Text(
                            'Kabadi AI',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: AppTypography.of(context).body,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availWidth =
            constraints.maxWidth.isFinite ? constraints.maxWidth : size.width;
        final availHeight =
            constraints.maxHeight.isFinite ? constraints.maxHeight : size.height;
        final panelWidth = (availWidth - 24).clamp(260.0, 400.0);
        final panelHeight = (availHeight - 24).clamp(220.0, 480.0);

        return Stack(
          children: [
            Positioned(
              right: 12,
              bottom: 12,
              child: Material(
                elevation: 12,
                borderRadius: BorderRadius.circular(18),
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                child: Container(
                  width: panelWidth,
                  height: panelHeight,
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.borderLight),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      // Header
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: const BoxDecoration(
                          gradient: AppColors.primaryGradient,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: AppColors.accent,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Kabadi AI',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: AppTypography.of(context)
                                      .cardHeading,
                                ),
                              ),
                            ),
                            DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedLanguage,
                                dropdownColor: AppColors.primaryDark,
                                iconEnabledColor: Colors.white,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: AppTypography.of(context).secondary,
                                  fontWeight: FontWeight.w600,
                                ),
                                items: _languages.entries
                                    .map(
                                      (e) => DropdownMenuItem(
                                        value: e.key,
                                        child: Text(e.value),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _selectedLanguage = v);
                                  }
                                },
                              ),
                            ),
                            IconButton(
                              tooltip: 'Open Full Chat & Voice',
                              onPressed: _openFullScreen,
                              icon: const Icon(
                                Icons.open_in_new_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Minimize',
                              onPressed: () => setState(() => _isOpen = false),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Messages
                      Expanded(
                        child: _messages.isEmpty
                            ? ListView(
                                padding: const EdgeInsets.all(14),
                                children: [
                                  Text(
                                    'Ask recycling, valuation, ScrapDNA, pooling, or auction questions in English, हिन्दी, or मराठी.',
                                    style: TextStyle(
                                      fontSize: AppTypography.of(context).secondary,
                                      color: AppColors.textSecondary,
                                      height: 1.45,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: _starterPrompts
                                        .map(
                                          (p) => ActionChip(
                                            label: Text(
                                              p,
                                              style: TextStyle(
                                                fontSize: AppTypography.of(context).statusChip,
                                              ),
                                            ),
                                            onPressed: () => _sendMessage(p),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                controller: _scrollCtrl,
                                padding: const EdgeInsets.all(12),
                                itemCount:
                                    _messages.length + (_isSending ? 1 : 0),
                                itemBuilder: (ctx, i) {
                                  if (i >= _messages.length) {
                                    return const Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding: EdgeInsets.all(8),
                                        child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  final msg = _messages[i];
                                  return Align(
                                    alignment: msg.isUser
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      constraints: BoxConstraints(
                                        maxWidth: panelWidth * 0.82,
                                      ),
                                      decoration: BoxDecoration(
                                        color: msg.isUser
                                            ? AppColors.primary
                                            : msg.isError
                                                ? AppColors.errorContainer
                                                : AppColors.surfaceVariant,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        msg.text,
                                        style: TextStyle(
                                          fontSize: AppTypography.of(context).secondary,
                                          height: 1.45,
                                          color: msg.isUser
                                              ? Colors.white
                                              : msg.isError
                                                  ? AppColors.error
                                                  : AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),

                      // Input bar
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 6, 8, 8),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: AppColors.borderLight),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _inputCtrl,
                                minLines: 1,
                                maxLines: 3,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => _sendMessage(),
                                decoration: const InputDecoration(
                                  hintText: 'Ask Kabadi AI...',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filled(
                              tooltip: 'Send message',
                              onPressed:
                                  _isSending ? null : () => _sendMessage(),
                              icon: const Icon(Icons.send_rounded, size: 19),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
