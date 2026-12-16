import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/offline_cache.dart';
import '../../core/services/outbox.dart';
import '../auth/auth_provider.dart';

class ClubsState {
  final List<Club> clubs;
  final bool loading;
  final bool isOfflineFallback;
  final String? error;

  const ClubsState({
    this.clubs = const [],
    this.loading = false,
    this.isOfflineFallback = false,
    this.error,
  });
}

class ClubsNotifier extends StateNotifier<ClubsState> {
  final Ref _ref;

  ClubsNotifier(this._ref) : super(const ClubsState(loading: true)) {
    loadClubs();
  }

  Future<void> loadClubs() async {
    final profile = _ref.read(authProvider).profile;
    state = ClubsState(clubs: state.clubs, loading: true);
    final cache = _ref.read(offlineCacheProvider);
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/clubs');
      final rawList = data['clubs'] as List<dynamic>? ?? [];
      final clubs = rawList.map((e) => Club.fromJson(e as Map<String, dynamic>)).toList();
      if (profile != null) await cache.saveClubs(profile.uid, clubs);
      state = ClubsState(
        clubs: clubs,
        loading: false,
      );
    } catch (err) {
      if (profile != null) {
        final cached = await cache.loadClubs(profile.uid);
        if (cached.isNotEmpty) {
          state = ClubsState(
            clubs: cached,
            loading: false,
            isOfflineFallback: true,
          );
          return;
        }
      }
      state = ClubsState(clubs: state.clubs, loading: false, error: err.toString());
    }
  }

  /// Join a club. Returns null on success, an error message on failure.
  /// When offline the join is queued in the outbox (optimistic UI stays).
  Future<String?> joinClub(String clubId) async {
    final previous = state.clubs;
    state = ClubsState(
      clubs: previous
          .map((c) => c.id == clubId
              ? c.copyWith(memberCount: c.memberCount + 1, isMember: true)
              : c)
          .toList(),
      isOfflineFallback: state.isOfflineFallback,
    );
    if (!_ref.read(connectivityProvider)) {
      await _ref.read(outboxProvider.notifier).enqueue(
        'club_join',
        {'clubId': clubId},
      );
      return null;
    }
    try {
      await _ref.read(apiClientProvider).postJson('/clubs/$clubId/join', {});
      return null;
    } catch (err) {
      state = ClubsState(clubs: previous);
      return err.toString();
    }
  }

  /// Leave a club. Returns null on success, an error message on failure.
  /// When offline the leave is queued in the outbox (optimistic UI stays).
  Future<String?> leaveClub(String clubId) async {
    final previous = state.clubs;
    state = ClubsState(
      clubs: previous
          .map((c) => c.id == clubId
              ? c.copyWith(memberCount: c.memberCount > 0 ? c.memberCount - 1 : 0, isMember: false)
              : c)
          .toList(),
      isOfflineFallback: state.isOfflineFallback,
    );
    if (!_ref.read(connectivityProvider)) {
      await _ref.read(outboxProvider.notifier).enqueue(
        'club_leave',
        {'clubId': clubId},
      );
      return null;
    }
    try {
      await _ref.read(apiClientProvider).postJson('/clubs/$clubId/leave', {});
      return null;
    } catch (err) {
      state = ClubsState(clubs: previous);
      return err.toString();
    }
  }
}

final clubsProvider = StateNotifierProvider<ClubsNotifier, ClubsState>(
  (ref) => ClubsNotifier(ref),
);
