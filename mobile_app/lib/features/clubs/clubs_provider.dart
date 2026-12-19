import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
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
      final clubs =
          rawList.map((e) => Club.fromJson(e as Map<String, dynamic>)).toList();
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
      state = ClubsState(
          clubs: state.clubs,
          loading: false,
          error: friendlyErrorMessage(err,
              isAr: _ref.read(localeProvider).languageCode == 'ar'));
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
      return friendlyErrorMessage(err,
          isAr: _ref.read(localeProvider).languageCode == 'ar');
    }
  }

  /// Leave a club. Returns null on success, an error message on failure.
  /// When offline the leave is queued in the outbox (optimistic UI stays).
  Future<String?> leaveClub(String clubId) async {
    final previous = state.clubs;
    state = ClubsState(
      clubs: previous
          .map((c) => c.id == clubId
              ? c.copyWith(
                  memberCount: c.memberCount > 0 ? c.memberCount - 1 : 0,
                  isMember: false)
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
      return friendlyErrorMessage(err,
          isAr: _ref.read(localeProvider).languageCode == 'ar');
    }
  }

  Club? clubById(String id) {
    for (final c in state.clubs) {
      if (c.id == id) return c;
    }
    return null;
  }

  void _replaceClub(Club updated) {
    state = ClubsState(
      clubs: state.clubs.map((c) => c.id == updated.id ? updated : c).toList(),
      isOfflineFallback: state.isOfflineFallback,
    );
  }

  /// Club admin (own club) / app admin: save display fields.
  /// Returns null on success, a friendly error key otherwise.
  Future<String?> updateClub(String clubId, Map<String, dynamic> fields) async {
    try {
      final data = await _ref
          .read(apiClientProvider)
          .patchJson('/clubs/$clubId', fields);
      final club = Club.fromJson(data['club'] as Map<String, dynamic>);
      final previous = clubById(clubId);
      _replaceClub(club.copyWith(isMember: previous?.isMember ?? false));
      return null;
    } catch (_) {
      return 'error';
    }
  }

  /// Upload cover/profile image (base64, already downscaled by the picker).
  Future<String?> uploadClubImage(
      String clubId, String kind, String contentType, String dataBase64) async {
    try {
      final data = await _ref.read(apiClientProvider).postJson(
            '/clubs/$clubId/image',
            {
              'kind': kind,
              'contentType': contentType,
              'dataBase64': dataBase64
            },
            timeout: const Duration(seconds: 60),
          );
      final club = Club.fromJson(data['club'] as Map<String, dynamic>);
      final previous = clubById(clubId);
      _replaceClub(club.copyWith(isMember: previous?.isMember ?? false));
      return null;
    } catch (_) {
      return 'error';
    }
  }

  /// Members of a club (club_admin of that club / app admin only).
  Future<List<Map<String, dynamic>>> fetchMembers(String clubId) async {
    final data =
        await _ref.read(apiClientProvider).getJson('/clubs/$clubId/members');
    return (data['members'] as List<dynamic>? ?? [])
        .map((e) => e as Map<String, dynamic>)
        .toList();
  }

  /// Assign a club role to a member. Returns null on success.
  Future<String?> updateMemberRole(
      String clubId, String userId, String memberRole) async {
    try {
      await _ref.read(apiClientProvider).patchJson(
        '/clubs/$clubId/members/$userId',
        {'memberRole': memberRole},
      );
      return null;
    } catch (_) {
      return 'error';
    }
  }
}

final clubsProvider = StateNotifierProvider<ClubsNotifier, ClubsState>(
  (ref) => ClubsNotifier(ref),
);

/// Club publications feed (« Actualités »), newest first, with the same
/// silent offline fallback as the clubs list.
class PublicationsState {
  final List<ClubPublication> publications;
  final bool loading;
  final bool isOfflineFallback;
  final String? error;

  const PublicationsState({
    this.publications = const [],
    this.loading = false,
    this.isOfflineFallback = false,
    this.error,
  });
}

class PublicationsNotifier extends StateNotifier<PublicationsState> {
  final Ref _ref;

  PublicationsNotifier(this._ref)
      : super(const PublicationsState(loading: true)) {
    loadPublications();
  }

  Future<void> loadPublications() async {
    final profile = _ref.read(authProvider).profile;
    state = PublicationsState(publications: state.publications, loading: true);
    final cache = _ref.read(offlineCacheProvider);
    try {
      final data =
          await _ref.read(apiClientProvider).getJson('/clubs/publications');
      final publications = (data['publications'] as List<dynamic>? ?? [])
          .map((e) => ClubPublication.fromJson(e as Map<String, dynamic>))
          .toList();
      if (profile != null) {
        await cache.savePublications(profile.uid, publications);
      }
      state = PublicationsState(publications: publications);
    } catch (err) {
      if (profile != null) {
        final cached = await cache.loadPublications(profile.uid);
        if (cached.isNotEmpty) {
          state = PublicationsState(
            publications: cached,
            isOfflineFallback: true,
          );
          return;
        }
      }
      state = PublicationsState(
        publications: state.publications,
        error: friendlyErrorMessage(err,
            isAr: _ref.read(localeProvider).languageCode == 'ar'),
      );
    }
  }

  ClubPublication? byId(String id) {
    for (final pub in state.publications) {
      if (pub.id == id) return pub;
    }
    return null;
  }

  /// Publish for a club (own club_admin / app admin). Returns null on
  /// success, a friendly error key otherwise. The backend notifies all
  /// students and professors.
  Future<String?> createPublication(
      String clubId, Map<String, dynamic> fields) async {
    try {
      await _ref.read(apiClientProvider).postJson(
            '/clubs/$clubId/publications',
            fields,
            timeout: const Duration(seconds: 60),
          );
      await loadPublications();
      return null;
    } catch (_) {
      return 'error';
    }
  }

  Future<String?> updatePublication(
      String clubId, String pubId, Map<String, dynamic> fields) async {
    try {
      await _ref.read(apiClientProvider).patchJson(
            '/clubs/$clubId/publications/$pubId',
            fields,
            timeout: const Duration(seconds: 60),
          );
      await loadPublications();
      return null;
    } catch (_) {
      return 'error';
    }
  }

  Future<String?> deletePublication(String clubId, String pubId) async {
    try {
      await _ref
          .read(apiClientProvider)
          .deleteJson('/clubs/$clubId/publications/$pubId');
      state = PublicationsState(
        publications:
            state.publications.where((pub) => pub.id != pubId).toList(),
        isOfflineFallback: state.isOfflineFallback,
      );
      return null;
    } catch (_) {
      return 'error';
    }
  }
}

final publicationsProvider =
    StateNotifierProvider<PublicationsNotifier, PublicationsState>(
  (ref) => PublicationsNotifier(ref),
);
