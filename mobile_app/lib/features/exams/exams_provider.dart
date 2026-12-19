import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_cache.dart';
import '../auth/auth_provider.dart';
import '../reminders/reminders_provider.dart';

class ExamsState {
  final List<Exam> exams;
  final bool loading;
  final bool isOfflineFallback;
  final String? error;
  final Set<String> remindedIds;

  const ExamsState({
    this.exams = const [],
    this.loading = false,
    this.isOfflineFallback = false,
    this.error,
    this.remindedIds = const {},
  });
}

class ExamsNotifier extends StateNotifier<ExamsState> {
  final Ref _ref;

  ExamsNotifier(this._ref) : super(const ExamsState(loading: true)) {
    loadExams();
  }

  Future<void> loadExams() async {
    final profile = _ref.read(authProvider).profile;
    state = ExamsState(
        exams: state.exams, loading: true, remindedIds: state.remindedIds);
    final cache = _ref.read(offlineCacheProvider);
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/exams');
      final rawList = data['exams'] as List<dynamic>? ?? [];
      final exams =
          rawList.map((e) => Exam.fromJson(e as Map<String, dynamic>)).toList();
      if (profile != null) await cache.saveExams(profile.uid, exams);
      state = ExamsState(
        exams: exams,
        loading: false,
        remindedIds: state.remindedIds,
      );
    } catch (err) {
      if (profile != null) {
        final cached = await cache.loadExams(profile.uid);
        if (cached.isNotEmpty) {
          state = ExamsState(
            exams: cached,
            loading: false,
            isOfflineFallback: true,
            remindedIds: state.remindedIds,
          );
          return;
        }
      }
      state = ExamsState(
          exams: state.exams,
          loading: false,
          error: friendlyErrorMessage(err,
              isAr: _ref.read(localeProvider).languageCode == 'ar'),
          remindedIds: state.remindedIds);
    }
  }

  /// Creates a student reminder for [exam] on the exam date.
  /// Returns null on success, an error message on failure.
  Future<String?> createReminder(Exam exam) async {
    try {
      final isAr = _ref.read(localeProvider).languageCode == 'ar';
      final title = isAr
          ? 'امتحان: ${exam.courseTitleAr} (${exam.courseCode})'
          : 'Examen : ${exam.courseTitleFr} (${exam.courseCode})';
      final notes = isAr
          ? 'القاعة ${exam.roomLabel} — ${exam.start}–${exam.end}'
          : 'Salle ${exam.roomLabel} — ${exam.start}–${exam.end}';
      final err = await _ref
          .read(remindersProvider.notifier)
          .addReminder(title, notes, exam.date);
      if (err != null) return err;
      state = ExamsState(
          exams: state.exams, remindedIds: {...state.remindedIds, exam.id});
      return null;
    } catch (err) {
      return friendlyErrorMessage(err,
          isAr: _ref.read(localeProvider).languageCode == 'ar');
    }
  }
}

final examsProvider = StateNotifierProvider<ExamsNotifier, ExamsState>(
  (ref) => ExamsNotifier(ref),
);
