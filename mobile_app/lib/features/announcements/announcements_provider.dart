import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_cache.dart';
import '../auth/auth_provider.dart';

class AnnouncementsState {
  final List<Announcement> announcements;
  final bool loading;
  final bool isOfflineFallback;
  final String? error;

  const AnnouncementsState({
    this.announcements = const [],
    this.loading = false,
    this.isOfflineFallback = false,
    this.error,
  });
}

class AnnouncementsNotifier extends StateNotifier<AnnouncementsState> {
  final Ref _ref;

  AnnouncementsNotifier(this._ref)
      : super(const AnnouncementsState(loading: true)) {
    loadAnnouncements();
  }

  Future<void> loadAnnouncements() async {
    final profile = _ref.read(authProvider).profile;
    state =
        AnnouncementsState(announcements: state.announcements, loading: true);
    final cache = _ref.read(offlineCacheProvider);
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/announcements');
      final rawList = data['announcements'] as List<dynamic>? ?? [];
      final items = rawList
          .map((e) => Announcement.fromJson(e as Map<String, dynamic>))
          .toList();
      if (profile != null) {
        await cache.saveAnnouncements(profile.uid, items);
      }
      state = AnnouncementsState(announcements: items, loading: false);
    } catch (err) {
      if (profile != null) {
        final cached = await cache.loadAnnouncements(profile.uid);
        if (cached.isNotEmpty) {
          state = AnnouncementsState(
            announcements: cached,
            loading: false,
            isOfflineFallback: true,
          );
          return;
        }
      }
      state = AnnouncementsState(
        announcements: state.announcements,
        loading: false,
        error: friendlyErrorMessage(err,
            isAr: _ref.read(localeProvider).languageCode == 'ar'),
      );
    }
  }
}

final announcementsProvider =
    StateNotifierProvider<AnnouncementsNotifier, AnnouncementsState>(
  (ref) => AnnouncementsNotifier(ref),
);
