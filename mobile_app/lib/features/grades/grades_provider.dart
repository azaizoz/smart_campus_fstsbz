import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_cache.dart';
import '../auth/auth_provider.dart';

class GradesState {
  final List<Grade> grades;
  final bool loading;
  final bool isOfflineFallback;
  final String? error;

  const GradesState({
    this.grades = const [],
    this.loading = false,
    this.isOfflineFallback = false,
    this.error,
  });

  double? get semesterAverage {
    final avgs =
        grades.where((g) => g.average != null).map((g) => g.average!).toList();
    if (avgs.isEmpty) return null;
    final sum = avgs.reduce((a, b) => a + b);
    return (sum / avgs.length * 100).round() / 100;
  }
}

class GradesNotifier extends StateNotifier<GradesState> {
  final Ref _ref;

  GradesNotifier(this._ref) : super(const GradesState(loading: true)) {
    loadGrades();
  }

  Future<void> loadGrades() async {
    final profile = _ref.read(authProvider).profile;
    state = GradesState(grades: state.grades, loading: true);
    final cache = _ref.read(offlineCacheProvider);
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/grades');
      final rawList = data['grades'] as List<dynamic>? ?? [];
      final grades = rawList
          .map((e) => Grade.fromJson(e as Map<String, dynamic>))
          .toList();
      if (profile != null) await cache.saveGrades(profile.uid, grades);
      state = GradesState(grades: grades, loading: false);
    } catch (err) {
      if (profile != null) {
        final cached = await cache.loadGrades(profile.uid);
        if (cached.isNotEmpty) {
          state = GradesState(
            grades: cached,
            loading: false,
            isOfflineFallback: true,
          );
          return;
        }
      }
      state = GradesState(
        grades: state.grades,
        loading: false,
        error: friendlyErrorMessage(err,
            isAr: _ref.read(localeProvider).languageCode == 'ar'),
      );
    }
  }
}

final gradesProvider = StateNotifierProvider<GradesNotifier, GradesState>(
  (ref) => GradesNotifier(ref),
);
