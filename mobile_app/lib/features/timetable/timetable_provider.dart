import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/offline_cache.dart';
import '../auth/auth_provider.dart';

class TimetableState {
  final List<TimetableEntry> entries;
  final List<ClassCancellation> cancellations;
  final bool loading;
  final bool isOfflineFallback;
  final String? error;

  const TimetableState({
    this.entries = const [],
    this.cancellations = const [],
    this.loading = false,
    this.isOfflineFallback = false,
    this.error,
  });
}

class TimetableNotifier extends StateNotifier<TimetableState> {
  final Ref _ref;

  TimetableNotifier(this._ref) : super(const TimetableState(loading: true)) {
    loadTimetable();
  }

  Future<void> loadTimetable() async {
    final profile = _ref.read(authProvider).profile;
    if (profile == null) {
      state = const TimetableState(entries: [], loading: false);
      return;
    }

    state = TimetableState(
      entries: state.entries,
      cancellations: state.cancellations,
      loading: true,
    );
    final cache = _ref.read(offlineCacheProvider);

    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/timetable');
      final rawList = data['entries'] as List<dynamic>? ?? [];
      final entries = rawList
          .map((e) => TimetableEntry.fromJson(e as Map<String, dynamic>))
          .toList();

      List<ClassCancellation> cancellations = state.cancellations;
      try {
        final cancelData = await api.getJson('/cancellations');
        final rawCancel = cancelData['cancellations'] as List<dynamic>? ?? [];
        cancellations = rawCancel
            .map((e) => ClassCancellation.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        cancellations = const [];
      }

      await cache.saveTimetable(profile.uid, entries);
      state = TimetableState(
        entries: entries,
        cancellations: cancellations,
        loading: false,
        isOfflineFallback: false,
      );
    } catch (err) {
      final cached = await cache.loadTimetable(profile.uid);
      if (cached.isNotEmpty) {
        state = TimetableState(
          entries: cached,
          cancellations: state.cancellations,
          loading: false,
          isOfflineFallback: true,
        );
      } else {
        // First launch with no cache: say so plainly when offline.
        final online = await ConnectivityService().isOnline();
        final isAr = _ref.read(localeProvider).languageCode == 'ar';
        state = TimetableState(
          entries: const [],
          loading: false,
          error: online
              ? friendlyErrorMessage(err,
                  isAr: _ref.read(localeProvider).languageCode == 'ar')
              : (isAr
                  ? 'أول مرة لازم connexion — حاول كي يرجع الـ réseau'
                  : 'Première ouverture : une connexion est nécessaire — réessaie quand le réseau revient'),
        );
      }
    }
  }
}

final timetableProvider =
    StateNotifierProvider<TimetableNotifier, TimetableState>(
  (ref) => TimetableNotifier(ref),
);
