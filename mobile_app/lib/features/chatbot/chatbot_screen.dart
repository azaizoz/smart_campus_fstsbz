import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/contracts/models.dart';
import '../../core/platform.dart';
import '../../core/theme/app_theme.dart';
import '../grades/grades_provider.dart';
import 'chatbot_provider.dart';

/// Assistant IA / AI compagnon. Unscoped: general assistant.
/// Scoped (from a matière or a PDF): answers grounded in the
/// professor's course PDFs, with source + page, and a 3-question quiz.
/// Voice reader: local TTS (flutter_tts) — Arabic voice for تونسي /
/// العربية (there is no official Darija voice on Android), fr-FR for
/// Français. Works offline.
class ChatbotScreen extends ConsumerStatefulWidget {
  const ChatbotScreen({super.key, this.scope = const ChatScope()});

  final ChatScope scope;

  @override
  ConsumerState<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends ConsumerState<ChatbotScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  int _seenCount = 0;

  // --- Voice reader state ---
  final FlutterTts _tts = FlutterTts();

  /// Index of the message being read (null = silent).
  int? _speakingIndex;
  bool _paused = false;

  /// Character offset where the current utterance started (resume
  /// speaks the remaining substring — flutter_tts has no true resume).
  int _speakBase = 0;

  /// Last progress offset inside the current utterance.
  int _progressOffset = 0;

  /// Highlighted sentence range in the spoken message, when the
  /// platform reports progress (Android does; if it never fires,
  /// there is simply no highlight).
  int? _highlightStart;
  int? _highlightEnd;

  double _speed = 1.0; // 0.8 | 1.0 | 1.25

  // --- Voice input (speech_to_text) ---
  final SpeechToText _speech = SpeechToText();
  bool _speechReady = false;
  bool _listening = false;
  bool _warnedNoArabicVoice = false;

  @override
  void initState() {
    super.initState();
    _tts.setCompletionHandler(_onSpeechDone);
    _tts.setCancelHandler(_onSpeechDone);
    _tts.setErrorHandler((_) => _onSpeechDone());
    _tts.setProgressHandler((text, start, end, word) {
      if (!mounted || _speakingIndex == null) return;
      _progressOffset = start;
      final messages = ref.read(chatbotProvider(widget.scope)).messages;
      if (_speakingIndex! >= messages.length) return;
      final full = messages[_speakingIndex!].text;
      final at = (_speakBase + start).clamp(0, full.length);
      final (s, e) = _sentenceBounds(full, at);
      setState(() {
        _highlightStart = s;
        _highlightEnd = e;
      });
    });
    _restoreSpeed();
  }

  Future<void> _restoreSpeed() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getDouble('ai_tts_speed');
    if (saved != null && mounted) setState(() => _speed = saved);
  }

  @override
  void dispose() {
    if (!isLinuxDesktop) {
      _tts.stop();
      _speech.cancel();
    }
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSpeechDone() {
    if (!mounted) return;
    setState(() {
      _speakingIndex = null;
      _paused = false;
      _highlightStart = null;
      _highlightEnd = null;
      _speakBase = 0;
      _progressOffset = 0;
    });
  }

  (int, int) _sentenceBounds(String text, int at) {
    var start = at;
    while (start > 0 && !'.!?؟\n'.contains(text[start - 1])) {
      start--;
    }
    var end = at;
    while (end < text.length && !'.!?؟\n'.contains(text[end])) {
      end++;
    }
    if (end < text.length) end++;
    return (start, end);
  }

  Future<void> _applyVoice(String language) async {
    if (isLinuxDesktop) return; // flutter_tts has no Linux voice
    // flutter_tts rate: 0.5 ≈ normal speed on Android.
    await _tts.setSpeechRate(_speed * 0.5);
    if (language == 'fr') {
      await _tts.setLanguage('fr-FR');
      return;
    }
    // تونسي / العربية: no Darija TTS voice exists — read the Arabic
    // script with an Arabic voice (ar-TN when the phone has it).
    for (final candidate in ['ar-TN', 'ar-SA', 'ar']) {
      final available = await _tts.isLanguageAvailable(candidate);
      if (available == true) {
        await _tts.setLanguage(candidate);
        return;
      }
    }
    if (!_warnedNoArabicVoice && mounted) {
      _warnedNoArabicVoice = true;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('ما فماش صوت عربي في التليفون — حمّلو من إعدادات التليفون '
                'باش تسمع بالعربية'),
      ));
    }
  }

  Future<void> _speak(int index, String text, {int from = 0}) async {
    if (isLinuxDesktop) {
      // No TTS on Linux v1: say so instead of a dead button.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(Localizations.localeOf(context).languageCode == 'ar'
              ? 'القراءة الصوتية ما تخدمش على الـ PC توا'
              : "La lecture vocale n'est pas disponible sur PC pour le moment"),
        ));
      }
      return;
    }
    final language = ref.read(chatbotProvider(widget.scope)).language;
    await _tts.stop();
    await _applyVoice(language);
    setState(() {
      _speakingIndex = index;
      _paused = false;
      _speakBase = from;
      _progressOffset = 0;
      _highlightStart = null;
      _highlightEnd = null;
    });
    await _tts.speak(text.substring(from));
  }

  Future<void> _pause() async {
    if (isLinuxDesktop) return;
    // No true pause/resume in flutter_tts: stop and remember where
    // the reading was; resume speaks the rest of the message.
    await _tts.stop();
    if (!mounted) return;
    setState(() => _paused = true);
  }

  Future<void> _resume(String text) async {
    final index = _speakingIndex;
    if (index == null) return;
    final from = (_speakBase + _progressOffset).clamp(0, text.length);
    await _speak(index, text, from: from);
  }

  Future<void> _stopSpeech() async {
    if (isLinuxDesktop) return;
    await _tts.stop();
    _onSpeechDone();
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _speed = speed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('ai_tts_speed', speed);
    await _tts.setSpeechRate(speed * 0.5);
  }

  String _micLocale(String language) => switch (language) {
        'fr' => 'fr_FR',
        'ar' => 'ar',
        _ => 'ar_TN',
      };

  void _micSnack(String language) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(switch (language) {
        'fr' => "Le micro n'est pas disponible ou l'autorisation a été "
            'refusée. Tu peux écrire ta question, ou autoriser le micro '
            'dans les réglages du téléphone.',
        'ar' => 'الميكروفون غير متاح أو تم رفض الإذن. يمكنك كتابة سؤالك، '
            'أو السماح بالميكروفون من إعدادات الهاتف.',
        _ => 'الميكرو ما يخدمش توا ولا الإذن ترفض. تنجم تكتب سؤالك، '
            'ولا تسمح بالميكرو من إعدادات التليفون.',
      }),
    ));
  }

  /// Mic tap: initialise once (permission prompt is the system's),
  /// listen in the chip language (تونسي → ar-TN, العربية → ar,
  /// Français → fr-FR), partial text fills the composer, the final
  /// result is sent. Any denial / missing recognizer (emulator)
  /// shows a friendly message — never a raw error.
  Future<void> _toggleMic() async {
    final language = ref.read(chatbotProvider(widget.scope)).language;
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    try {
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onError: (_) {
            if (mounted) setState(() => _listening = false);
          },
          onStatus: (status) {
            if (mounted && (status == 'done' || status == 'notListening')) {
              setState(() => _listening = false);
            }
          },
        );
      }
      if (!_speechReady || !await _speech.hasPermission) {
        _micSnack(language);
        return;
      }
      // Pick the closest installed recognizer locale.
      var localeId = _micLocale(language);
      try {
        final locales = await _speech.locales();
        final ids = locales.map((l) => l.localeId).toList();
        if (!ids.contains(localeId)) {
          final prefix = language == 'fr' ? 'fr' : 'ar';
          localeId = ids.firstWhere(
            (id) => id.startsWith(prefix),
            orElse: () => localeId,
          );
        }
      } catch (_) {
        // Keep the requested locale; listen() will fail friendly.
      }
      if (!mounted) return;
      setState(() => _listening = true);
      await _speech.listen(
        onResult: (result) {
          if (!mounted) return;
          final words = result.recognizedWords.trim();
          if (words.isNotEmpty) {
            _inputController.text = words;
            _inputController.selection =
                TextSelection.fromPosition(TextPosition(offset: words.length));
          }
          if (result.finalResult) {
            setState(() => _listening = false);
            if (words.isNotEmpty) _send(words);
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          partialResults: true,
          cancelOnError: true,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
      _micSnack(language);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send([String? text]) async {
    final msg = (text ?? _inputController.text).trim();
    if (msg.isEmpty) return;
    _inputController.clear();
    await ref.read(chatbotProvider(widget.scope).notifier).send(msg);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatbotProvider(widget.scope));
    // Chat UI follows the selected reply language (تونسي/العربية =
    // Arabic script UI, Français = French UI).
    final isAr = state.language != 'fr';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (state.messages.length != _seenCount) {
      _seenCount = state.messages.length;
      _scrollToBottom();
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Stack(
              children: [
                const CircleAvatar(
                  radius: 20,
                  backgroundColor: AppColors.teal,
                  child: Icon(Icons.smart_toy_outlined,
                      color: AppColors.lime, size: 22),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: AppColors.lime,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: isDark ? AppColors.ink : AppColors.cream,
                          width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isAr ? 'المساعد الذكي' : 'Assistant IA',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    state.language == 'tn'
                        ? 'يرد بالدارجة'
                        : state.language == 'ar'
                            ? 'يرد بالعربية'
                            : 'Répond en français',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton.icon(
              onPressed: () {
                final next = _speed == 0.8
                    ? 1.0
                    : _speed == 1.0
                        ? 1.25
                        : 0.8;
                _setSpeed(next);
              },
              icon: const Icon(Icons.speed, size: 15),
              label: Text(_speed == 1.0 ? '1.0x' : '${_speed}x'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                backgroundColor: AppColors.yellow,
                foregroundColor: AppColors.ink,
                side: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _languageBar(state, isDark),
          if (widget.scope.isScoped) _scopeBanner(isDark),
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              children: [
                if (!widget.scope.isScoped) ...[
                  _briefingCard(state, isAr, isDark),
                  if (state.briefing != null &&
                      state.briefing!.absenceAlerts.isNotEmpty)
                    _absenceCard(state, isAr, isDark),
                ],
                for (var i = 0; i < state.messages.length; i++)
                  state.messages[i].kind == 'text'
                      ? _bubble(i, state.messages[i], isAr, isDark)
                      : _inlineCard(
                          state.messages[i].kind, state, isAr, isDark),
                if (state.messages.length <= 1 && !state.sending)
                  _quickChips(state, isAr, isDark),
                if (state.sending)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: _TypingDots(),
                    ),
                  ),
                if (state.error != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkSurface
                          : const Color(0xFFF9DCEB),
                      border: Border.all(color: AppColors.pink),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Directionality(
                      textDirection:
                          isAr ? TextDirection.rtl : TextDirection.ltr,
                      child: Text(
                        state.error!,
                        textAlign: TextAlign.start,
                        style: TextStyle(
                          color: isDark ? AppColors.cream : AppColors.ink,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                if (state.suggestions.isNotEmpty && !state.sending)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: state.suggestions
                          .map((s) => ActionChip(
                              label: Text(s),
                              onPressed: () => _chipAction(s, state)))
                          .toList(),
                    ),
                  ),
                if (state.quiz.isNotEmpty) _quizCard(state, isAr, isDark),
              ],
            ),
          ),
          if (widget.scope.pdfId != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: state.quizLoading
                        ? null
                        : () {
                            ref
                                .read(chatbotProvider(widget.scope).notifier)
                                .loadQuiz();
                            _scrollToBottom();
                          },
                    icon: state.quizLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.quiz_outlined, size: 18),
                    label: Text(
                        isAr ? 'اعملي quiz على الدرس' : 'Quiz sur ce cours'),
                  ),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkSurface : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF3A3542)
                              : const Color(0xFFE8DFC8),
                        ),
                      ),
                      child: Directionality(
                        textDirection:
                            isAr ? TextDirection.rtl : TextDirection.ltr,
                        child: TextField(
                          controller: _inputController,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: _listening
                                ? (isAr
                                    ? 'نسمع فيك... احكي'
                                    : "Je t'écoute... parle")
                                : (isAr
                                    ? (isLinuxDesktop
                                        ? 'اكتب سؤالك...'
                                        : 'اكتب سؤالك ولا احكي بالميكرو...')
                                    : (isLinuxDesktop
                                        ? 'Écris ta question...'
                                        : 'Écris ou parle au micro...')),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 13),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!isLinuxDesktop) ...[
                    const SizedBox(width: 8),
                    Material(
                      color: _listening
                          ? AppColors.pink
                          : (isDark
                              ? AppColors.darkSurface
                              : const Color(0xFFFFEFC2)),
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: isAr ? 'احكي بالميكرو' : 'Parler au micro',
                        onPressed: state.sending ? null : _toggleMic,
                        icon: Icon(
                          _listening ? Icons.stop : Icons.mic_none,
                          color: _listening
                              ? Colors.white
                              : (isDark ? AppColors.lime : AppColors.teal),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Material(
                    color: AppColors.pink,
                    shape: const CircleBorder(),
                    child: IconButton(
                      onPressed: state.sending ? null : () => _send(),
                      icon: const Icon(Icons.send, color: Colors.white),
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

  Widget _languageBar(ChatbotState state, bool isDark) {
    final languages = <(String, String)>[
      ('tn', 'تونسي'),
      ('ar', 'العربية'),
      ('fr', 'Français'),
    ];
    // One fitting row, no scroll, no cut chip: the three language
    // chips fully visible + a compact speed button that cycles
    // 0.8x -> 1.0x -> 1.25x on tap.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          for (final (code, label) in languages) ...[
            ChoiceChip(
              label: Text(label),
              selected: state.language == code,
              selectedColor: AppColors.lime,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              onSelected: (_) => ref
                  .read(chatbotProvider(widget.scope).notifier)
                  .setLanguage(code),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _scopeBanner(bool isDark) {
    final label = widget.scope.pdfTitle ?? widget.scope.courseTitle ?? '';
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : const Color(0xFFD6EAF3),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.picture_as_pdf, size: 16, color: AppColors.teal),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isDark ? AppColors.cream : AppColors.ink,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(int index, ChatMessage msg, bool isAr, bool isDark) {
    final isUser = msg.role == 'user';
    final isSpeaking = _speakingIndex == index;
    final botBg = isDark ? AppColors.darkSurface : Colors.white;
    final botFg = isDark ? AppColors.cream : AppColors.ink;

    Widget textWidget;
    if (!isUser &&
        isSpeaking &&
        _highlightStart != null &&
        _highlightEnd != null &&
        _highlightEnd! <= msg.text.length) {
      textWidget = RichText(
        text: TextSpan(
          style: TextStyle(color: botFg, fontSize: 15, height: 1.4),
          children: [
            TextSpan(text: msg.text.substring(0, _highlightStart)),
            TextSpan(
              text: msg.text.substring(_highlightStart!, _highlightEnd!),
              style: const TextStyle(
                backgroundColor: AppColors.yellow,
                color: AppColors.ink,
              ),
            ),
            TextSpan(text: msg.text.substring(_highlightEnd!)),
          ],
        ),
      );
    } else {
      textWidget = Text(
        msg.text,
        textAlign: TextAlign.start,
        style: TextStyle(
          color: isUser ? Colors.white : botFg,
          fontSize: 15,
          height: 1.4,
        ),
      );
    }
    // Arabic-script chat (تونسي/العربية) must lay out RTL even when
    // the app locale is French, otherwise mixed text clips/reorders
    // at the bubble edges.
    textWidget = Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: textWidget,
    );

    final bubble = Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width * 0.85,
      ),
      decoration: BoxDecoration(
        color: isUser ? AppColors.teal : botBg,
        borderRadius: BorderRadius.circular(24),
        border: isUser
            ? null
            : Border.all(
                color:
                    isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          textWidget,
          if (!isUser && msg.page != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF3A3542) : const Color(0xFFE7F6C9),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '📄 ${msg.pdfTitle ?? ''} — ${isAr ? 'صفحة' : 'page'} '
                '${msg.page}',
                style: TextStyle(
                  color: isDark ? AppColors.lime : AppColors.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (!isUser && msg.source == 'general') ...[
            const SizedBox(height: 8),
            _tagChip(
              switch (ref.read(chatbotProvider(widget.scope)).language) {
                'fr' => 'Explication générale, pas du cours',
                'ar' => 'شرح عام، ليس من الدرس',
                _ => 'شرح عام، موش من الدرس',
              },
              isDark ? const Color(0xFF3A3542) : const Color(0xFFFFEFC2),
              isDark ? AppColors.yellow : AppColors.ink,
            ),
          ],
          if (!isUser && msg.source == 'course' && msg.page == null) ...[
            const SizedBox(height: 8),
            _tagChip(
              isAr ? 'من درس الأستاذ' : 'Depuis le cours du professeur',
              isDark ? const Color(0xFF3A3542) : const Color(0xFFE7F6C9),
              isDark ? AppColors.lime : AppColors.ink,
            ),
          ],
          if (!isUser && msg.reminderCreated) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF2E3A1E) : const Color(0xFFE7F6C9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.lime),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.alarm_on_outlined,
                      size: 18, color: AppColors.teal),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      (isAr ? 'تم إنشاء التذكير ✓' : 'Rappel créé ✓') +
                          (msg.reminderLabel != null
                              ? '\n${msg.reminderLabel}'
                              : ''),
                      style: TextStyle(
                        color: isDark ? AppColors.cream : AppColors.ink,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!isUser)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isSpeaking)
                  TextButton.icon(
                    onPressed: () => _speak(index, msg.text),
                    icon: const Icon(Icons.volume_up_outlined, size: 18),
                    label: Text(isAr ? 'اسمع' : 'Écouter'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.teal,
                    ),
                  )
                else if (!_paused) ...[
                  TextButton.icon(
                    onPressed: _pause,
                    icon: const Icon(Icons.pause_circle_outline, size: 18),
                    label: Text(isAr ? 'وقف' : 'Pause'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.teal,
                    ),
                  ),
                  IconButton(
                    tooltip: isAr ? 'سكّر الصوت' : 'Arrêter',
                    visualDensity: VisualDensity.compact,
                    onPressed: _stopSpeech,
                    icon: const Icon(Icons.stop_circle_outlined, size: 20),
                  ),
                ] else ...[
                  IconButton(
                    tooltip: isAr ? 'كمّل' : 'Reprendre',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _resume(msg.text),
                    icon: const Icon(Icons.play_circle_outline, size: 20),
                  ),
                  TextButton.icon(
                    onPressed: () => _speak(index, msg.text),
                    icon: const Icon(Icons.replay, size: 18),
                    label: Text(isAr ? 'عاود' : 'Recommencer'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.teal,
                    ),
                  ),
                  IconButton(
                    tooltip: isAr ? 'سكّر الصوت' : 'Arrêter',
                    visualDensity: VisualDensity.compact,
                    onPressed: _stopSpeech,
                    icon: const Icon(Icons.stop_circle_outlined, size: 20),
                  ),
                ],
                if (widget.scope.pdfId != null)
                  TextButton.icon(
                    onPressed: () {
                      ref
                          .read(chatbotProvider(widget.scope).notifier)
                          .loadQuiz();
                      _scrollToBottom();
                    },
                    icon: const Icon(Icons.quiz_outlined, size: 18),
                    label: Text(isAr ? 'Quiz من الدرس' : 'Quiz du cours'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.pink,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
    if (isUser) {
      return Align(alignment: Alignment.centerRight, child: bubble);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: CircleAvatar(
            radius: 15,
            backgroundColor: AppColors.teal,
            child:
                Icon(Icons.smart_toy_outlined, color: AppColors.lime, size: 17),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(child: bubble),
      ],
    );
  }

  Widget _tagChip(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text,
            style: TextStyle(
                color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
      );

  /// Quick-chip routing: card actions stay in the chat, the rest are
  /// real questions to the assistant.
  void _chipAction(String chip, ChatbotState state) {
    final notifier = ref.read(chatbotProvider(widget.scope).notifier);
    final lang = state.language;
    bool matches(String tn, String ar, String fr) =>
        chip == tn || chip == ar || chip == fr;
    if (chip == 'Quiz' && widget.scope.pdfId != null) {
      notifier.loadQuiz();
    } else if (matches(
        'خطة مراجعة DS', 'خطة مراجعة DS', 'Plan de révision DS')) {
      notifier.addCard('revision');
    } else if (matches(
        'حاسبة النقاط', 'حاسبة النقاط', 'Calculateur de notes')) {
      notifier.addCard('calculator');
    } else if (matches(
        'قاعة فارغة توا؟', 'قاعة فارغة الآن؟', 'Salle libre ?')) {
      notifier.addCard('freerooms');
    } else if (matches('اقترحلي club', 'اقترح ناديا', 'Propose-moi un club')) {
      notifier.addCard('club');
    } else if (matches(
        'لخّصلي آخر annonce', 'لخّص آخر إعلان', 'Résume la dernière annonce')) {
      notifier.summarizeAnnouncement();
    } else if (matches(
        'ذكّرني قبل DS', 'ذكّرني قبل DS', 'Rappelle-moi avant le DS')) {
      _send(switch (lang) {
        'fr' => 'Rappelle-moi avant le prochain DS',
        'ar' => 'ذكّرني قبل أقرب DS',
        _ => 'ذكّرني قبل أقرب DS',
      });
    } else {
      _send(chip);
    }
    _scrollToBottom();
  }

  Widget _quickChips(ChatbotState state, bool isAr, bool isDark) {
    final scoped = widget.scope.isScoped;
    final chips = switch (state.language) {
      'fr' => [
          "Qu'est-ce que j'ai aujourd'hui ?",
          'Mes notes',
          'Prochain DS ?',
          'Explique-moi un cours',
          'Quiz',
          if (!scoped) ...[
            'Plan de révision DS',
            'Calculateur de notes',
            'Salle libre ?',
            'Résume la dernière annonce',
            'Rappelle-moi avant le DS',
            'Propose-moi un club',
          ],
        ],
      'ar' => [
          'ماذا لدي اليوم؟',
          'نتائجي',
          'أقرب DS؟',
          'اشرح لي درسا',
          'Quiz',
          if (!scoped) ...[
            'خطة مراجعة DS',
            'حاسبة النقاط',
            'قاعة فارغة الآن؟',
            'لخّص آخر إعلان',
            'ذكّرني قبل DS',
            'اقترح ناديا',
          ],
        ],
      _ => [
          'شنوة عندي اليوم؟',
          'نتائجي',
          'أقرب DS؟',
          'فسّرلي درس',
          'Quiz',
          if (!scoped) ...[
            'خطة مراجعة DS',
            'حاسبة النقاط',
            'قاعة فارغة توا؟',
            'لخّصلي آخر annonce',
            'ذكّرني قبل DS',
            'اقترحلي club',
          ],
        ],
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10, left: 38),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final chip in chips)
            ActionChip(
              label: Text(chip),
              backgroundColor:
                  isDark ? AppColors.darkSurface : const Color(0xFFFFEFC2),
              side: BorderSide(
                color:
                    isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
              ),
              labelStyle:
                  TextStyle(color: isDark ? AppColors.cream : AppColors.ink),
              onPressed: () => _chipAction(chip, state),
            ),
        ],
      ),
    );
  }

  // ---------- Morning briefing + mood ----------
  Widget _briefingCard(ChatbotState state, bool isAr, bool isDark) {
    final lang = state.language;
    final b = state.briefing;
    final hour = DateTime.now().hour;
    final greeting = switch (lang) {
      'fr' => hour < 18 ? 'Bonjour !' : 'Bonsoir !',
      'ar' => hour < 12
          ? 'صباح الخير!'
          : hour < 18
              ? 'نهارك سعيد!'
              : 'مساء الخير!',
      _ => hour < 12
          ? 'صباح الخير!'
          : hour < 18
              ? 'نهارك زين!'
              : 'مساء الخير!',
    };
    final fg = isDark ? AppColors.cream : AppColors.ink;
    String sessionsLine() {
      if (b == null) return '';
      final n = b.sessionsToday.length;
      final first = n > 0 ? b.sessionsToday.first : null;
      final count = switch (lang) {
        'fr' => n == 0 ? "Pas de cours aujourd'hui" : '$n cours aujourd\'hui',
        'ar' => n == 0 ? 'لا دروس اليوم' : 'عندك $n حصص اليوم',
        _ => n == 0 ? 'ما عندكش دروس اليوم' : 'عندك $n حصص اليوم',
      };
      if (first == null) return count;
      return '$count · ${first.courseName}'
          '${first.startTime.isNotEmpty ? ' ${first.startTime}' : ''}'
          '${first.roomName.isNotEmpty ? ' · ${first.roomName}' : ''}';
    }

    String examLine() {
      final e = b?.nearestExam;
      if (e == null) return '';
      final name = e.courseName.isNotEmpty ? e.courseName : e.title;
      final days = e.daysLeft;
      final when = days == null
          ? e.date
          : switch (lang) {
              'fr' => days == 0
                  ? "aujourd'hui"
                  : days == 1
                      ? 'demain'
                      : 'dans $days jours',
              'ar' => days == 0
                  ? 'اليوم'
                  : days == 1
                      ? 'غدا'
                      : 'بعد $days أيام',
              _ => days == 0
                  ? 'اليوم'
                  : days == 1
                      ? 'غدوة'
                      : 'بعد $days أيام',
            };
      return 'DS $name — $when';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : const Color(0xFFD6EAF3),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.teal, width: 1.2),
      ),
      child: Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.wb_sunny_outlined, color: AppColors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(greeting,
                      style: TextStyle(
                          color: fg,
                          fontSize: 17,
                          fontWeight: FontWeight.bold)),
                ),
                if (state.briefingLoading)
                  const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            if (b != null) ...[
              const SizedBox(height: 8),
              _briefLine(Icons.school_outlined, sessionsLine(), fg),
              if (examLine().isNotEmpty)
                _briefLine(Icons.alarm_outlined, examLine(), fg),
              if (b.ftouriBalance != null)
                _briefLine(
                  Icons.restaurant_outlined,
                  switch (lang) {
                    'fr' => 'Ftouri : ${b.ftouriBalance} tickets',
                    'ar' => 'فطوري: ${b.ftouriBalance} تذاكر',
                    _ => 'Ftouri: عندك ${b.ftouriBalance} تذاكر',
                  },
                  fg,
                ),
            ] else if (!state.briefingLoading) ...[
              const SizedBox(height: 6),
              Text(
                switch (lang) {
                  'fr' => 'Ton résumé du jour arrive bientôt.',
                  'ar' => 'ملخص يومك يصل قريبا.',
                  _ => 'ملخص نهارك يجيك قريب.',
                },
                style: TextStyle(color: fg, height: 1.4),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              switch (lang) {
                'fr' => 'Comment tu te sens ?',
                'ar' => 'كيف تشعر اليوم؟',
                _ => 'كيفاش تحس روحك اليوم؟',
              },
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (mood, label) in switch (lang) {
                  'fr' => [
                      ('ok', 'Ça va'),
                      ('stressed', 'Stressé'),
                      ('tired', 'Fatigué'),
                    ],
                  'ar' => [
                      ('ok', 'بخير'),
                      ('stressed', 'متوتر'),
                      ('tired', 'متعب'),
                    ],
                  _ => [
                      ('ok', 'لاباس'),
                      ('stressed', 'متوتر'),
                      ('tired', 'تعبان'),
                    ],
                })
                  ActionChip(
                    label: Text(label),
                    backgroundColor:
                        isDark ? const Color(0xFF3A3542) : AppColors.yellow,
                    side: BorderSide.none,
                    labelStyle: TextStyle(
                        color: isDark ? AppColors.cream : AppColors.ink,
                        fontWeight: FontWeight.w600),
                    onPressed: () {
                      ref
                          .read(chatbotProvider(widget.scope).notifier)
                          .addMood(mood);
                      _scrollToBottom();
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _briefLine(IconData icon, String text, Color fg) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 17, color: AppColors.teal),
            const SizedBox(width: 8),
            Expanded(
                child: Text(text, style: TextStyle(color: fg, height: 1.35))),
          ],
        ),
      );

  Widget _absenceCard(ChatbotState state, bool isAr, bool isDark) {
    final lang = state.language;
    final fg = isDark ? AppColors.cream : AppColors.ink;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : const Color(0xFFF9DCEB),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.pink, width: 1.2),
      ),
      child: Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning_amber_outlined, color: AppColors.pink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    switch (lang) {
                      'fr' => 'Attention aux absences',
                      'ar' => 'انتبه للغيابات',
                      _ => 'رد بالك من الغيابات',
                    },
                    style: TextStyle(
                        color: fg, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final a in state.briefing!.absenceAlerts)
              _briefLine(
                Icons.event_busy_outlined,
                '${a.courseName} — ' +
                    switch (lang) {
                      'fr' => '${a.absent} absences / ${a.present} présences',
                      'ar' => '${a.absent} غياب / ${a.present} حضور',
                      _ => '${a.absent} غياب / ${a.present} حضور',
                    } +
                    (a.rate != null
                        ? ' (${(a.rate! <= 1 ? a.rate! * 100 : a.rate!).toStringAsFixed(0)}%)'
                        : ''),
                fg,
              ),
          ],
        ),
      ),
    );
  }

  // ---------- Inline cards ----------
  Widget _inlineCard(String kind, ChatbotState state, bool isAr, bool isDark) {
    final lang = state.language;
    final fg = isDark ? AppColors.cream : AppColors.ink;
    final b = state.briefing;
    Widget shell(IconData icon, String title, List<Widget> children,
            {VoidCallback? onTap}) =>
        Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Directionality(
                textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, color: AppColors.teal),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(title,
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold)),
                        ),
                        if (onTap != null)
                          const Icon(Icons.chevron_right,
                              color: AppColors.muted),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
        );
    String waiting() => switch (lang) {
          'fr' => 'Je prépare ça, réessaie dans un instant si ça tarde.',
          'ar' => 'أحضّر ذلك، حاول مجددا بعد لحظات إن تأخر.',
          _ => 'نحضّر في هذا، عاود جرّب بعد لحظات كان بطّى.',
        };

    switch (kind) {
      case 'calculator':
        final grades = ref.watch(gradesProvider).grades;
        return _GradeCalculator(grades: grades, language: lang, isDark: isDark);
      case 'revision':
        final plan = b?.revisionPlan ?? const <RevisionItem>[];
        return shell(
          Icons.menu_book_outlined,
          switch (lang) {
            'fr' => 'Plan de révision DS',
            'ar' => 'خطة مراجعة DS',
            _ => 'خطة مراجعة DS',
          },
          [
            if (plan.isEmpty)
              Text(waiting(), style: TextStyle(color: fg, height: 1.4))
            else
              for (final item in plan)
                _briefLine(
                  Icons.check_circle_outline,
                  [
                    if (item.date.isNotEmpty) item.date,
                    if (item.courseName.isNotEmpty) item.courseName,
                    if (item.label.isNotEmpty) item.label,
                  ].join(' · '),
                  fg,
                ),
          ],
        );
      case 'freerooms':
        final rooms = b?.freeRooms ?? const <FreeRoomInfo>[];
        return shell(
          Icons.meeting_room_outlined,
          switch (lang) {
            'fr' => 'Salles libres',
            'ar' => 'قاعات فارغة',
            _ => 'قاعات فارغة توا',
          },
          [
            if (rooms.isEmpty)
              Text(waiting(), style: TextStyle(color: fg, height: 1.4))
            else
              for (final r in rooms.take(5))
                _briefLine(
                  Icons.door_front_door_outlined,
                  r.roomName +
                      (r.freeUntil.isNotEmpty
                          ? switch (lang) {
                              'fr' => ' — libre jusqu\'à ${r.freeUntil}',
                              'ar' => ' — فارغة حتى ${r.freeUntil}',
                              _ => ' — فارغة حتى ${r.freeUntil}',
                            }
                          : ''),
                  fg,
                ),
          ],
          onTap: () => context.push('/rooms/free'),
        );
      case 'club':
        final club = b?.clubSuggestion;
        return shell(
          Icons.groups_outlined,
          switch (lang) {
            'fr' => 'Un club pour toi',
            'ar' => 'نادٍ يناسبك',
            _ => 'Club ينجم يعجبك',
          },
          [
            if (club == null)
              Text(waiting(), style: TextStyle(color: fg, height: 1.4))
            else ...[
              Text(club.name,
                  style: TextStyle(
                      color: fg, fontSize: 16, fontWeight: FontWeight.bold)),
              if (club.reason.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(club.reason, style: TextStyle(color: fg, height: 1.4)),
              ],
              if (club.latestPublicationTitle.isNotEmpty) ...[
                const SizedBox(height: 6),
                _briefLine(
                    Icons.campaign_outlined, club.latestPublicationTitle, fg),
              ],
            ],
          ],
          onTap: club != null && club.clubId.isNotEmpty
              ? () => context.push('/clubs/${club.clubId}')
              : () => context.push('/clubs'),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _quizCard(ChatbotState state, bool isAr, bool isDark) {
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final answered = state.quizAnswers.where((a) => a != null).length;
    final correct = [
      for (var i = 0; i < state.quiz.length; i++)
        if (state.quizAnswers[i] == state.quiz[i].answerIndex) i,
    ].length;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.teal, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.quiz_outlined, color: AppColors.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'Quiz على الدرس' : 'Quiz sur le cours',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (answered == state.quiz.length && state.quiz.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$correct / ${state.quiz.length}',
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          for (var qi = 0; qi < state.quiz.length; qi++) ...[
            const SizedBox(height: 16),
            Text(
              '${qi + 1}. ${state.quiz[qi].question}',
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            if (state.quiz[qi].page != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '📄 ${isAr ? 'صفحة' : 'page'} ${state.quiz[qi].page}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            const SizedBox(height: 8),
            for (var oi = 0; oi < state.quiz[qi].options.length; oi++)
              _quizOption(state, qi, oi, isDark),
          ],
        ],
      ),
    );
  }

  Widget _quizOption(ChatbotState state, int qi, int oi, bool isDark) {
    final question = state.quiz[qi];
    final chosen = state.quizAnswers[qi];
    final isChosen = chosen == oi;
    final isCorrect = question.answerIndex == oi;
    final revealed = chosen != null;

    Color? bg;
    Color fg = isDark ? AppColors.cream : AppColors.ink;
    IconData? icon;
    if (revealed && isCorrect) {
      bg = AppColors.lime;
      fg = AppColors.ink;
      icon = Icons.check_circle;
    } else if (revealed && isChosen && !isCorrect) {
      bg = AppColors.pink;
      fg = Colors.white;
      icon = Icons.cancel;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: revealed
            ? null
            : () => ref
                .read(chatbotProvider(widget.scope).notifier)
                .answerQuiz(qi, oi),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg ??
                (isDark ? const Color(0xFF3A3542) : const Color(0xFFFFF4E0)),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  question.options[oi],
                  style: TextStyle(color: fg, fontSize: 14),
                ),
              ),
              if (icon != null) Icon(icon, color: fg, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Inline grade calculator: matière from real grades when available
/// (TP/DS prefilled), otherwise manual inputs. Moyenne =
/// TP×20% + DS×30% + Examen×50%, plus the examen note needed for 10.
class _GradeCalculator extends StatefulWidget {
  const _GradeCalculator({
    required this.grades,
    required this.language,
    required this.isDark,
  });
  final List<Grade> grades;
  final String language;
  final bool isDark;

  @override
  State<_GradeCalculator> createState() => _GradeCalculatorState();
}

class _GradeCalculatorState extends State<_GradeCalculator> {
  final _tp = TextEditingController();
  final _ds = TextEditingController();
  double _examen = 10;
  int _selected = -1; // -1 = manual

  @override
  void dispose() {
    _tp.dispose();
    _ds.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  void _pick(int index) {
    setState(() {
      _selected = index;
      if (index >= 0) {
        final g = widget.grades[index];
        _tp.text = g.tp?.toString() ?? '';
        _ds.text = g.ds?.toString() ?? '';
        if (g.examen != null) _examen = g.examen!.clamp(0, 20);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.language;
    final isAr = lang != 'fr';
    final fg = widget.isDark ? AppColors.cream : AppColors.ink;
    final tp = _parse(_tp);
    final ds = _parse(_ds);
    final moyenne =
        (tp != null && ds != null) ? tp * 0.2 + ds * 0.3 + _examen * 0.5 : null;
    // Examen note needed for moyenne = 10: (10 - .2TP - .3DS) / .5
    final needed =
        (tp != null && ds != null) ? (10 - tp * 0.2 - ds * 0.3) / 0.5 : null;
    String fmt(double v) => v.toStringAsFixed(2);

    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          isDense: true,
        );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.yellow, width: 1.5),
      ),
      child: Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.calculate_outlined, color: AppColors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    switch (lang) {
                      'fr' => 'Calculateur de notes',
                      'ar' => 'حاسبة النقاط',
                      _ => 'حاسبة النقاط',
                    },
                    style: TextStyle(
                        color: fg, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('TP 20% · DS 30% · ${isAr ? 'امتحان' : 'Examen'} 50%',
                style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            if (widget.grades.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _selected,
                isExpanded: true,
                decoration: deco(isAr ? 'المادة' : 'Matière'),
                items: [
                  DropdownMenuItem(
                    value: -1,
                    child: Text(isAr ? 'إدخال يدوي' : 'Saisie manuelle'),
                  ),
                  for (var i = 0; i < widget.grades.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        (isAr
                                ? widget.grades[i].courseTitleAr
                                : widget.grades[i].courseTitleFr)
                            .ifEmpty(widget.grades[i].courseCode),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => _pick(v ?? -1),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tp,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: deco('TP / 20'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _ds,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: deco('DS / 20'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('${isAr ? 'امتحان' : 'Examen'}: ${fmt(_examen)}',
                    style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
              ],
            ),
            Slider(
              value: _examen,
              min: 0,
              max: 20,
              divisions: 40,
              activeColor: AppColors.pink,
              label: fmt(_examen),
              onChanged: (v) => setState(() => _examen = v),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: widget.isDark
                    ? const Color(0xFF3A3542)
                    : const Color(0xFFFFEFC2),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                moyenne == null
                    ? switch (lang) {
                        'fr' => 'Entre tes notes TP et DS pour calculer.',
                        'ar' => 'أدخل نقطتي TP و DS للحساب.',
                        _ => 'دخّل نقاط TP و DS باش نحسبولك.',
                      }
                    : [
                        '${isAr ? 'المعدل' : 'Moyenne'}: ${fmt(moyenne)} / 20',
                        if (needed != null)
                          needed <= 0
                              ? (isAr
                                  ? 'راك ناجح حتى بلا امتحان ✓'
                                  : 'Déjà au-dessus de 10 sans examen ✓')
                              : needed > 20
                                  ? (isAr
                                      ? 'يلزمك ${fmt(needed)} في الامتحان — صعيبة، أما ركّز على الباقي'
                                      : 'Il faudrait ${fmt(needed)} à l\'examen — dur, vise le reste')
                                  : (isAr
                                      ? 'يلزمك ${fmt(needed)} في الامتحان باش توصل 10'
                                      : 'Il te faut ${fmt(needed)} à l\'examen pour avoir 10'),
                      ].join('\n'),
                style: TextStyle(
                    color: fg, fontWeight: FontWeight.w600, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

/// Three bouncing dots while the AI is typing.
class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(left: 38),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
        ),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Opacity(
                opacity:
                    0.3 + 0.7 * ((_controller.value * 3 - i) % 1).clamp(0, 1),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.teal,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
