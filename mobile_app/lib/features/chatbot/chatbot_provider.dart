import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_provider.dart';

/// Optional scope of an AI conversation: a whole matière, or one PDF.
/// Unscoped = the general Assistant IA (existing chatbot intents).
class ChatScope {
  final String? courseId;
  final String? pdfId;
  final String? pdfTitle;
  final String? courseTitle;

  const ChatScope({this.courseId, this.pdfId, this.pdfTitle, this.courseTitle});

  bool get isScoped => courseId != null || pdfId != null;

  @override
  bool operator ==(Object other) =>
      other is ChatScope &&
      other.courseId == courseId &&
      other.pdfId == pdfId &&
      other.pdfTitle == pdfTitle &&
      other.courseTitle == courseTitle;

  @override
  int get hashCode => Object.hash(courseId, pdfId, pdfTitle, courseTitle);
}

class ChatMessage {
  final String role; // 'user' | 'bot'
  final String text;

  /// Source of a course answer (from POST /api/ai/ask), when present.
  final String? pdfTitle;
  final int? page;

  /// Answer origin from POST /ai/ask:
  /// local | course | general | support | cache | limit.
  final String? source;

  /// Optional backend label (e.g. general-knowledge disclaimer).
  final String? label;

  /// True when the backend created a smart reminder for this reply.
  final bool reminderCreated;
  final String? reminderLabel;

  /// 'text' or an inline card kind rendered by the screen:
  /// revision | calculator | freerooms | club.
  final String kind;

  const ChatMessage({
    required this.role,
    required this.text,
    this.pdfTitle,
    this.page,
    this.source,
    this.label,
    this.reminderCreated = false,
    this.reminderLabel,
    this.kind = 'text',
  });
}

class QuizQuestion {
  final String question;
  final List<String> options;
  final int answerIndex;
  final int? page;

  const QuizQuestion({
    required this.question,
    required this.options,
    required this.answerIndex,
    this.page,
  });

  factory QuizQuestion.fromJson(Map<String, dynamic> json) => QuizQuestion(
        question: json['question'] as String? ?? '',
        options: (json['options'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        answerIndex: (json['answerIndex'] as num?)?.toInt() ?? 0,
        page: (json['page'] as num?)?.toInt(),
      );
}

/// Morning briefing (GET /ai/briefing?language=tn). Every field is
/// parsed defensively: the endpoint may be absent on an older
/// backend, in which case the card simply does not show.
class BriefingSession {
  final String courseName;
  final String startTime;
  final String endTime;
  final String roomName;
  const BriefingSession(
      this.courseName, this.startTime, this.endTime, this.roomName);
}

class BriefingExam {
  final String title;
  final String courseName;
  final String date;
  final int? daysLeft;
  const BriefingExam(this.title, this.courseName, this.date, this.daysLeft);
}

class AbsenceAlert {
  final String courseName;
  final int absent;
  final int present;
  final double? rate;
  const AbsenceAlert(this.courseName, this.absent, this.present, this.rate);
}

class FreeRoomInfo {
  final String roomName;
  final String freeUntil;
  const FreeRoomInfo(this.roomName, this.freeUntil);
}

class ClubSuggestion {
  final String clubId;
  final String name;
  final String reason;
  final String latestPublicationTitle;
  const ClubSuggestion(
      this.clubId, this.name, this.reason, this.latestPublicationTitle);
}

class RevisionItem {
  final String date;
  final String label;
  final String courseName;
  const RevisionItem(this.date, this.label, this.courseName);
}

class AiBriefing {
  final String date;
  final List<BriefingSession> sessionsToday;
  final BriefingExam? nearestExam;
  final num? ftouriBalance;
  final List<AbsenceAlert> absenceAlerts;
  final List<FreeRoomInfo> freeRooms;
  final ClubSuggestion? clubSuggestion;
  final List<RevisionItem> revisionPlan;

  const AiBriefing({
    this.date = '',
    this.sessionsToday = const [],
    this.nearestExam,
    this.ftouriBalance,
    this.absenceAlerts = const [],
    this.freeRooms = const [],
    this.clubSuggestion,
    this.revisionPlan = const [],
  });

  static String _s(Map<String, dynamic> m, String k) => m[k]?.toString() ?? '';
  static List<Map<String, dynamic>> _maps(dynamic v) =>
      (v as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

  factory AiBriefing.fromJson(Map<String, dynamic> json) {
    final exam = json['nearestExam'];
    final club = json['clubSuggestion'];
    return AiBriefing(
      date: _s(json, 'date'),
      sessionsToday: _maps(json['sessionsToday'])
          .map((m) => BriefingSession(_s(m, 'courseName'), _s(m, 'startTime'),
              _s(m, 'endTime'), _s(m, 'roomName')))
          .toList(),
      nearestExam: exam is Map<String, dynamic>
          ? BriefingExam(_s(exam, 'title'), _s(exam, 'courseName'),
              _s(exam, 'date'), (exam['daysLeft'] as num?)?.toInt())
          : null,
      ftouriBalance: json['ftouriBalance'] as num?,
      absenceAlerts: _maps(json['absenceAlerts'])
          .map((m) => AbsenceAlert(
                _s(m, 'courseName'),
                (m['absent'] as num?)?.toInt() ?? 0,
                (m['present'] as num?)?.toInt() ?? 0,
                (m['rate'] as num?)?.toDouble(),
              ))
          .toList(),
      freeRooms: _maps(json['freeRooms'])
          .map((m) => FreeRoomInfo(_s(m, 'roomName'), _s(m, 'freeUntil')))
          .toList(),
      clubSuggestion: club is Map<String, dynamic>
          ? ClubSuggestion(_s(club, 'clubId'), _s(club, 'name'),
              _s(club, 'reason'), _s(club, 'latestPublicationTitle'))
          : null,
      revisionPlan: _maps(json['revisionPlan'])
          .map((m) =>
              RevisionItem(_s(m, 'date'), _s(m, 'label'), _s(m, 'courseName')))
          .toList(),
    );
  }
}

class ChatbotState {
  final List<ChatMessage> messages;
  final List<String> suggestions;
  final bool sending;
  final String? error;

  /// Reply language: 'tn' (تونسي) | 'ar' (العربية) | 'fr' (Français).
  final String language;

  /// Morning briefing (unscoped assistant only); null while loading
  /// or when the backend does not serve it yet.
  final AiBriefing? briefing;
  final bool briefingLoading;

  final List<QuizQuestion> quiz;

  /// Chosen option per quiz question (null = not answered yet).
  final List<int?> quizAnswers;
  final bool quizLoading;

  const ChatbotState({
    this.messages = const [],
    this.suggestions = const [],
    this.sending = false,
    this.error,
    this.language = 'tn',
    this.briefing,
    this.briefingLoading = false,
    this.quiz = const [],
    this.quizAnswers = const [],
    this.quizLoading = false,
  });

  ChatbotState copyWith({
    List<ChatMessage>? messages,
    List<String>? suggestions,
    bool? sending,
    String? error,
    String? language,
    AiBriefing? briefing,
    bool? briefingLoading,
    List<QuizQuestion>? quiz,
    List<int?>? quizAnswers,
    bool? quizLoading,
  }) {
    return ChatbotState(
      messages: messages ?? this.messages,
      suggestions: suggestions ?? this.suggestions,
      sending: sending ?? this.sending,
      error: error,
      language: language ?? this.language,
      briefing: briefing ?? this.briefing,
      briefingLoading: briefingLoading ?? this.briefingLoading,
      quiz: quiz ?? this.quiz,
      quizAnswers: quizAnswers ?? this.quizAnswers,
      quizLoading: quizLoading ?? this.quizLoading,
    );
  }
}

class ChatbotNotifier extends StateNotifier<ChatbotState> {
  final Ref _ref;
  final ChatScope scope;

  ChatbotNotifier(this._ref, this.scope)
      : super(ChatbotState(messages: [
          ChatMessage(role: 'bot', text: _welcome(scope, 'tn')),
        ])) {
    _restoreLanguage();
  }

  /// GET /ai/briefing — silent on failure (older backend / offline):
  /// the chat keeps working, the card just does not appear.
  Future<void> loadBriefing() async {
    if (scope.isScoped || state.briefingLoading) return;
    state = state.copyWith(briefingLoading: true);
    try {
      final api = _ref.read(apiClientProvider);
      final res = await api.getJson('/ai/briefing?language=${state.language}');
      if (!mounted) return;
      state = state.copyWith(
        briefing: AiBriefing.fromJson(res),
        briefingLoading: false,
      );
    } catch (_) {
      if (mounted) state = state.copyWith(briefingLoading: false);
    }
  }

  /// Mood check-in (لاباس / متوتر / تعبان): instant local supportive
  /// reply in the chosen language + gentle follow-up chips. No
  /// network, works offline, never medical advice.
  void addMood(String mood) {
    final lang = state.language;
    final userText = switch ((lang, mood)) {
      ('fr', 'ok') => 'Ça va',
      ('fr', 'stressed') => 'Je suis stressé',
      ('fr', _) => 'Je suis fatigué',
      ('ar', 'ok') => 'أنا بخير',
      ('ar', 'stressed') => 'أنا متوتر',
      ('ar', _) => 'أنا متعب',
      (_, 'ok') => 'لاباس',
      (_, 'stressed') => 'متوتر',
      _ => 'تعبان',
    };
    final reply = switch ((lang, mood)) {
      ('fr', 'ok') => "Super, content de l'entendre ! On garde ce rythme. "
          'Tu veux voir ton programme du jour ou réviser un cours ?',
      ('fr', 'stressed') =>
        "C'est normal avant les DS, respire un coup. On découpe le "
            'travail en petites étapes : je peux te préparer un plan '
            'de révision simple, sans te surcharger.',
      ('fr', _) => 'Repose-toi un peu, ton corps compte autant que tes notes. '
          'Une petite pause, de l\'eau, puis on reprend doucement '
          'quand tu veux.',
      ('ar', 'ok') => 'ممتاز، سعيد لسماع ذلك! لنحافظ على هذا الإيقاع. هل تريد '
          'رؤية برنامج اليوم أو مراجعة درس؟',
      ('ar', 'stressed') =>
        'هذا طبيعي قبل الامتحانات، خذ نفسا عميقا. نقسّم العمل إلى '
            'خطوات صغيرة: أستطيع تحضير خطة مراجعة بسيطة دون إرهاقك.',
      ('ar', _) => 'ارتح قليلا، صحتك مهمة بقدر نتائجك. استراحة قصيرة وكوب ماء، '
          'ثم نكمل بهدوء متى أردت.',
      (_, 'ok') => 'مبروك، فرحان نسمع هكا! نكمّلو بنفس الريتم. تحب تشوف برنامج '
          'اليوم ولا تراجع درس؟',
      (_, 'stressed') =>
        'عادي قبل الـ DS، خوذ نفس. نقسّمو الخدمة خطوات صغار: نجم '
            'نحضّرلك خطة مراجعة ساهلة، من غير ما نثقّل عليك.',
      _ => 'ارتاح شوية، صحتك مهمة قد نتائجك. وقفة صغيرة وكاس ماء، وبعد '
          'نكمّلو على راحتك وقت ما تحب.',
    };
    final followUps = switch (lang) {
      'fr' => ['Plan de révision DS', "Qu'est-ce que j'ai aujourd'hui ?"],
      'ar' => ['خطة مراجعة DS', 'ماذا لدي اليوم؟'],
      _ => ['خطة مراجعة DS', 'شنوة عندي اليوم؟'],
    };
    state = state.copyWith(
      messages: [
        ...state.messages,
        ChatMessage(role: 'user', text: userText),
        ChatMessage(role: 'bot', text: reply, source: 'local'),
      ],
      suggestions: followUps,
      error: null,
    );
  }

  /// Append an inline card (revision plan, grade calculator, free
  /// rooms, club suggestion) rendered by the screen from briefing /
  /// grades data.
  void addCard(String kind) {
    if (state.messages.isNotEmpty && state.messages.last.kind == kind) {
      return;
    }
    state = state.copyWith(
      messages: [
        ...state.messages,
        ChatMessage(role: 'bot', text: '', kind: kind),
      ],
      suggestions: const [],
      error: null,
    );
    if (state.briefing == null) loadBriefing();
  }

  /// POST /ai/announcement-summary — latest announcement when no id.
  Future<void> summarizeAnnouncement([String? announcementId]) async {
    if (state.sending) return;
    final ask = switch (state.language) {
      'fr' => "Résume la dernière annonce",
      'ar' => 'لخّص آخر إعلان',
      _ => 'لخّصلي آخر annonce',
    };
    state = state.copyWith(
      messages: [...state.messages, ChatMessage(role: 'user', text: ask)],
      sending: true,
      error: null,
      suggestions: const [],
    );
    try {
      final res = await _postWithRetry('/ai/announcement-summary', {
        if (announcementId != null) 'announcementId': announcementId,
        'language': state.language,
      });
      final summary = (res['summary'] ?? res['answer'] ?? '').toString();
      state = state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(
            role: 'bot',
            text: summary.isEmpty ? _friendlyError() : summary,
            source: res['source'] as String?,
          ),
        ],
        sending: false,
      );
    } catch (_) {
      state = state.copyWith(sending: false, error: _friendlyError());
    }
  }

  static String _welcome(ChatScope scope, String language) {
    if (language == 'fr') {
      if (scope.pdfTitle != null && scope.pdfTitle!.isNotEmpty) {
        return 'Salut ! Pose-moi tes questions sur « ${scope.pdfTitle} » — '
            'je réponds uniquement depuis ce cours, avec la page. Tu peux '
            'aussi demander un petit quiz.';
      }
      if (scope.courseTitle != null && scope.courseTitle!.isNotEmpty) {
        return 'Salut ! Pose-moi tes questions sur « ${scope.courseTitle} » — '
            'je réponds depuis les PDF du professeur, avec la source et la page.';
      }
      return 'Salut ! Je suis ton compagnon Mon Campus. Demande-moi ton '
          'emploi du temps, tes notes, ou tes cours.';
    }
    if (language == 'ar') {
      if (scope.pdfTitle != null && scope.pdfTitle!.isNotEmpty) {
        return 'مرحبا! اسألني عن درس «${scope.pdfTitle}» — أجيبك من هذا '
            'الدرس فقط، وأذكر لك الصفحة. يمكنك أيضا طلب اختبار قصير.';
      }
      if (scope.courseTitle != null && scope.courseTitle!.isNotEmpty) {
        return 'مرحبا! اسألني عن مادة «${scope.courseTitle}» — أجيبك من '
            'ملفات الأستاذ وأذكر لك المصدر والصفحة.';
      }
      return 'مرحبا! أنا رفيقك في Mon Campus. اسألني عن الجدول، النتائج، '
          'أو دروسك.';
    }
    if (scope.pdfTitle != null && scope.pdfTitle!.isNotEmpty) {
      return 'أهلا! اسألني على درس «${scope.pdfTitle}» — نجاوبك كان من '
          'الدرس هذا، ونقولك الصفحة. تنجم زادة تطلب quiz صغير.';
    }
    if (scope.courseTitle != null && scope.courseTitle!.isNotEmpty) {
      return 'أهلا! اسألني على مادة «${scope.courseTitle}» — نجاوبك من '
          'دروس الأستاذ (PDF) ونقولك المصدر والصفحة.';
    }
    return 'أهلا! أنا رفيقك في Mon Campus. نحكي بالتونسي — اسألني على '
        'الجدول، النتائج، ولا على دروسك.';
  }

  // Honest fallback: never blame the connexion when the AI/backend
  // is simply resting or restarting.
  String _friendlyError() => switch (state.language) {
        'fr' => "L'IA n'a pas répondu pour le moment, elle se repose "
            'peut-être. Réessaie dans quelques instants, ou demande-moi '
            'ton emploi du temps ou tes notes.',
        'ar' => 'لم يجب الذكاء الاصطناعي الآن، ربما يستريح قليلا. '
            'حاول مجددا بعد لحظات، أو اسألني عن جدولك أو نتائجك.',
        _ => 'الـ AI ما جاوبش توا، ينجم يكون يرتاح شوية. عاود جرّب '
            'بعد لحظات، ولا اسألني على جدولك ولا نتائجك.',
      };

  /// POST with one automatic retry: a backend restart or a transient
  /// network/Gemini hiccup must not dead-end the chat.
  Future<Map<String, dynamic>> _postWithRetry(
      String path, Map<String, dynamic> body) async {
    final api = _ref.read(apiClientProvider);
    try {
      // Backend Gemini chain (primary → fallback → primary, 20s each)
      // can legitimately take ~60s when Google is slow: wait for it
      // instead of timing out into the pink error.
      return await api.postJson(path, body,
          timeout: const Duration(seconds: 90));
    } catch (_) {
      await Future<void>.delayed(const Duration(seconds: 2));
      return api.postJson(path, body, timeout: const Duration(seconds: 90));
    }
  }

  Future<void> _restoreLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('ai_language');
    if (saved != null && const {'tn', 'ar', 'fr'}.contains(saved) && mounted) {
      state = state.copyWith(
        language: saved,
        // Only the welcome message so far: show it in the saved language.
        messages: state.messages.length == 1
            ? [ChatMessage(role: 'bot', text: _welcome(scope, saved))]
            : state.messages,
      );
    }
    loadBriefing();
  }

  Future<void> setLanguage(String language) async {
    state = state.copyWith(
      language: language,
      messages: state.messages.length == 1
          ? [ChatMessage(role: 'bot', text: _welcome(scope, language))]
          : state.messages,
      suggestions: const [],
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_language', language);
    loadBriefing();
  }

  Future<void> send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.sending) return;
    state = state.copyWith(
      messages: [...state.messages, ChatMessage(role: 'user', text: trimmed)],
      sending: true,
      error: null,
      suggestions: const [],
    );
    try {
      if (scope.isScoped) {
        // Grounded in the professor's PDFs only (POST /api/ai/ask).
        final res = await _postWithRetry('/ai/ask', {
          'question': trimmed,
          if (scope.courseId != null) 'courseId': scope.courseId,
          if (scope.pdfId != null) 'pdfId': scope.pdfId,
          'language': state.language,
        });
        final answer = (res['answer'] ?? res['reply'] ?? '').toString();
        state = state.copyWith(
          messages: [
            ...state.messages,
            _botFromAsk(res, answer),
          ],
          sending: false,
        );
      } else {
        // General assistant: unified /ai/ask (local intents, course,
        // general, support, smart reminders). Fall back to the legacy
        // /chatbot/ask when the backend does not serve it yet.
        Map<String, dynamic> res;
        try {
          res = await _postWithRetry('/ai/ask', {
            'question': trimmed,
            'message': trimmed,
            'language': state.language,
          });
        } catch (_) {
          final locale = _ref.read(localeProvider).languageCode;
          res = await _postWithRetry('/chatbot/ask', {
            'message': trimmed,
            'locale': locale,
            'language': state.language,
          });
        }
        final reply = (res['answer'] ?? res['reply'] ?? '').toString();
        final sugg = (res['suggestions'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
        state = state.copyWith(
          messages: [...state.messages, _botFromAsk(res, reply)],
          suggestions: sugg,
          sending: false,
        );
      }
    } catch (_) {
      // Friendly errors only — never the raw exception.
      state = state.copyWith(sending: false, error: _friendlyError());
    }
  }

  /// Build a bot message from an /ai/ask response, keeping the
  /// source / label / smart-reminder metadata for the UI chips.
  ChatMessage _botFromAsk(Map<String, dynamic> res, String text) {
    final reminder = res['reminderCreated'];
    String? reminderLabel;
    if (reminder is Map<String, dynamic>) {
      final parts = [
        reminder['title'],
        reminder['label'],
        reminder['date'],
        reminder['remindAt'],
      ].where((e) => e != null && e.toString().isNotEmpty).toList();
      if (parts.isNotEmpty) reminderLabel = parts.join(' · ');
    } else if (res['reminderLabel'] != null) {
      reminderLabel = res['reminderLabel'].toString();
    }
    return ChatMessage(
      role: 'bot',
      text: text.isEmpty ? _friendlyError() : text,
      pdfTitle: res['pdfTitle'] as String? ?? scope.pdfTitle,
      page: (res['page'] as num?)?.toInt(),
      source: res['source'] as String?,
      label: res['label'] as String?,
      reminderCreated: reminder == true || reminder is Map,
      reminderLabel: reminderLabel,
    );
  }

  /// 3-question quiz generated from the scoped PDF (POST /api/ai/quiz).
  Future<void> loadQuiz() async {
    final pdfId = scope.pdfId;
    if (pdfId == null || state.quizLoading) return;
    state = state.copyWith(quizLoading: true, error: null);
    try {
      final res = await _postWithRetry(
          '/ai/quiz', {'pdfId': pdfId, 'language': state.language});
      final questions = (res['questions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(QuizQuestion.fromJson)
          .toList();
      state = state.copyWith(
        quiz: questions,
        quizAnswers: List<int?>.filled(questions.length, null),
        quizLoading: false,
      );
    } catch (_) {
      state = state.copyWith(quizLoading: false, error: _friendlyError());
    }
  }

  void answerQuiz(int questionIndex, int optionIndex) {
    if (questionIndex < 0 || questionIndex >= state.quizAnswers.length) {
      return;
    }
    if (state.quizAnswers[questionIndex] != null) return;
    final answers = [...state.quizAnswers];
    answers[questionIndex] = optionIndex;
    state = state.copyWith(quizAnswers: answers);
  }
}

final chatbotProvider =
    StateNotifierProvider.family<ChatbotNotifier, ChatbotState, ChatScope>(
  (ref, scope) => ChatbotNotifier(ref, scope),
);
