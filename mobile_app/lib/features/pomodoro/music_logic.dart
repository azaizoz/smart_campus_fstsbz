import 'dart:convert';

// Pure music-library models + ordering rules for the Pomodoro
// « Musique » page. Kept separate from the provider so the sorting
// and YouTube-link parsing can be unit-tested without plugins.

enum MusicSortMode {
  /// من الجديد للقديم — most recently added first.
  newest,

  /// A-Z by title.
  az,

  /// ترتيبي — the order the student arranged by dragging.
  manual,
}

enum MusicRepeatMode { off, all, one }

enum MusicLibraryStatus {
  /// Permission not asked yet (or not checked).
  unknown,
  loading,
  granted,
  denied,
}

/// One song, either from the phone library (MediaStore, [source] =
/// 'phone', [path] is a content:// URI) or picked by the student and
/// copied into the app folder ([source] = 'picked', [path] is a file).
class MusicTrack {
  final String path;
  final String name;
  final String artist;
  final String album;
  final int durationMs;

  /// Seconds since epoch when the song was added to the phone
  /// (MediaStore DATE_ADDED) or picked into the app.
  final int dateAddedSeconds;
  final String source;

  /// MediaStore row id for phone songs (artwork lookup), else null.
  final int? mediaId;

  /// Folder of a phone song (MediaStore RELATIVE_PATH, e.g. 'Music/'),
  /// used to keep app/system audios under Android/ out of the list.
  final String relativePath;

  /// Remote artwork (YouTube thumbnail) for source 'youtube'.
  final String artworkUrl;

  const MusicTrack({
    required this.path,
    required this.name,
    this.artist = '',
    this.album = '',
    this.durationMs = 0,
    this.dateAddedSeconds = 0,
    this.source = 'picked',
    this.mediaId,
    this.relativePath = '',
    this.artworkUrl = '',
  });

  bool get isPhone => source == 'phone';

  /// YouTube track: [path] is the video id, audio is streamed.
  bool get isYoutube => source == 'youtube';

  /// True for app/system audios living under an Android/ folder
  /// (WhatsApp voice notes, app sounds...). Picked files are the
  /// student's explicit choice and are never excluded.
  bool get isExcludedSystemAudio =>
      isPhone && isExcludedAudioPath(relativePath);

  /// Stable identity used by the manual order and de-duplication.
  String get key => isPhone
      ? 'phone:$mediaId'
      : isYoutube
          ? 'youtube:$path'
          : 'picked:$path';

  Duration get duration => Duration(milliseconds: durationMs);

  Map<String, dynamic> toJson() => {
        'path': path,
        'name': name,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'dateAddedSeconds': dateAddedSeconds,
        'source': source,
        'mediaId': mediaId,
        'relativePath': relativePath,
        'artworkUrl': artworkUrl,
      };

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
        path: json['path'] as String? ?? '',
        name: json['name'] as String? ?? '',
        artist: json['artist'] as String? ?? '',
        album: json['album'] as String? ?? '',
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        dateAddedSeconds: (json['dateAddedSeconds'] as num?)?.toInt() ?? 0,
        source: json['source'] as String? ?? 'picked',
        mediaId: (json['mediaId'] as num?)?.toInt(),
        relativePath: json['relativePath'] as String? ?? '',
        artworkUrl: json['artworkUrl'] as String? ?? '',
      );

  /// Map coming from the Android MediaStore platform channel.
  factory MusicTrack.fromPhoneMap(Map<dynamic, dynamic> map) => MusicTrack(
        path: map['uri'] as String? ?? '',
        name: (map['title'] as String?)?.trim().isNotEmpty == true
            ? map['title'] as String
            : 'Sans titre',
        artist: _cleanTag(map['artist'] as String?),
        album: _cleanTag(map['album'] as String?),
        durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
        dateAddedSeconds: (map['dateAdded'] as num?)?.toInt() ?? 0,
        source: 'phone',
        mediaId: (map['id'] as num?)?.toInt(),
        relativePath: map['relativePath'] as String? ?? '',
      );

  static String _cleanTag(String? value) {
    final v = value?.trim() ?? '';
    return v == '<unknown>' ? '' : v;
  }
}

/// True when [path] (relative like 'Android/media/...' or absolute
/// like '/storage/emulated/0/Android/data/...') goes through an
/// Android folder. Real music folders (Music/, Download/...) pass.
bool isExcludedAudioPath(String? path) {
  final segments = (path ?? '')
      .replaceAll('\\', '/')
      .toLowerCase()
      .split('/')
      .where((e) => e.isNotEmpty);
  return segments.contains('android');
}

/// Drops phone tracks under Android/; picked tracks always stay.
List<MusicTrack> excludeSystemAudioTracks(List<MusicTrack> tracks) =>
    tracks.where((t) => !t.isExcludedSystemAudio).toList();

/// Phone-library cache: encoded once after a MediaStore query so
/// reopening Musique shows the list instantly instead of querying
/// (and showing 0 + a spinner) every time. Refresh stays manual.
String encodePhoneTrackCache(List<MusicTrack> tracks) =>
    jsonEncode(tracks.where((t) => t.isPhone).map((t) => t.toJson()).toList());

List<MusicTrack> decodePhoneTrackCache(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return excludeSystemAudioTracks(decoded
        .whereType<Map>()
        .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
        .where((t) => t.isPhone && t.path.isNotEmpty)
        .toList());
  } catch (_) {
    return const [];
  }
}

/// Saved music-list scroll offset, clamped to a sane range.
double sanitizeMusicScrollOffset(double? value) {
  if (value == null || value.isNaN || value.isInfinite || value < 0) {
    return 0;
  }
  return value > 1000000 ? 1000000 : value;
}

/// Orders [tracks] for display / playback queue.
///
/// Manual mode follows [manualOrder] (track keys); songs missing from
/// it (newly added to the phone) go last, newest first, so switching
/// to A-Z and back never erases the student's own order.
List<MusicTrack> sortMusicTracks(
  List<MusicTrack> tracks,
  MusicSortMode mode,
  List<String> manualOrder,
) {
  final sorted = [...tracks];
  int byNewest(MusicTrack a, MusicTrack b) {
    final byDate = b.dateAddedSeconds.compareTo(a.dateAddedSeconds);
    return byDate != 0
        ? byDate
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  switch (mode) {
    case MusicSortMode.newest:
      sorted.sort(byNewest);
    case MusicSortMode.az:
      sorted.sort((a, b) {
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return byName != 0 ? byName : byNewest(a, b);
      });
    case MusicSortMode.manual:
      final rank = <String, int>{
        for (var i = 0; i < manualOrder.length; i++) manualOrder[i]: i,
      };
      sorted.sort((a, b) {
        final ra = rank[a.key];
        final rb = rank[b.key];
        if (ra != null && rb != null) return ra.compareTo(rb);
        if (ra != null) return -1;
        if (rb != null) return 1;
        return byNewest(a, b);
      });
  }
  return sorted;
}

/// Extracts a YouTube video id from a pasted link or a bare id.
/// Returns null when the text is not a recognisable YouTube video.
String? parseYouTubeVideoId(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final bare = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (bare.hasMatch(text)) return text;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final host = uri.host.toLowerCase();
  String? candidate;
  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    candidate = uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
  } else if (host.contains('youtube.com') ||
      host.contains('youtube-nocookie.com')) {
    candidate = uri.queryParameters['v'];
    if (candidate == null && uri.pathSegments.length >= 2) {
      const kinds = {'embed', 'shorts', 'live', 'v'};
      if (kinds.contains(uri.pathSegments.first)) {
        candidate = uri.pathSegments[1];
      }
    }
  }
  if (candidate != null && bare.hasMatch(candidate)) return candidate;
  return null;
}

/// One video in the student's own YouTube list (Musique tab).
/// The list is editable by the student and persisted locally;
/// [defaultYtVideos] only seeds it on first run.
class YtVideo {
  final String id;
  final String titleAr;
  final String titleFr;
  final String channel;
  final String tag;
  final String? thumbnailUrl;

  const YtVideo({
    required this.id,
    required this.titleAr,
    required this.titleFr,
    this.channel = '',
    this.tag = '',
    this.thumbnailUrl,
  });

  String title(bool isAr) => isAr ? titleAr : titleFr;

  String get thumbnail => (thumbnailUrl != null && thumbnailUrl!.isNotEmpty)
      ? thumbnailUrl!
      : 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

  YtVideo copyWith({String? titleAr, String? titleFr, String? channel}) =>
      YtVideo(
        id: id,
        titleAr: titleAr ?? this.titleAr,
        titleFr: titleFr ?? this.titleFr,
        channel: channel ?? this.channel,
        tag: tag,
        thumbnailUrl: thumbnailUrl,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleAr': titleAr,
        'titleFr': titleFr,
        'channel': channel,
        'tag': tag,
        'thumbnailUrl': thumbnailUrl,
      };

  factory YtVideo.fromJson(Map<String, dynamic> json) => YtVideo(
        id: json['id'] as String? ?? '',
        titleAr: json['titleAr'] as String? ?? '',
        titleFr: json['titleFr'] as String? ?? '',
        channel: json['channel'] as String? ?? '',
        tag: json['tag'] as String? ?? '',
        thumbnailUrl: json['thumbnailUrl'] as String?,
      );
}

/// Seed list shown the first time only; afterwards the student's
/// own saved list (even an empty one) is what loads.
/// Known live-stream ids: they cannot play here, so the row shows
/// a LIVE badge instead of looking like a normal video. User-saved
/// lists keep their items; nothing is silently deleted.
const knownLiveYtIds = <String>{'jfKfPfyJRdk'};

/// Seed list: only non-live videos verified to resolve
/// (2026-12-19, VISIONOS resolver). The old live radio and two
/// unavailable piano videos were removed from the seed.
const defaultYtVideos = <YtVideo>[
  YtVideo(
      id: '8b3fqIBrNW0',
      titleAr: 'ميكس lofi هادي',
      titleFr: 'Mix lofi calme',
      channel: 'Lofi Girl',
      tag: 'lofi mix chill'),
  YtVideo(
      id: 'mPZkdNFkNps',
      titleAr: 'صوت المطر على الشباك',
      titleFr: 'Pluie sur la fenêtre',
      channel: 'Relaxing Ambience ASMR',
      tag: 'rain pluie مطر'),
  YtVideo(
      id: 'j9EOoxPHBp8',
      titleAr: 'مطر ورعد خفيف',
      titleFr: 'Pluie et tonnerre doux',
      channel: 'Tomoki Sawyer',
      tag: 'rain thunder مطر رعد'),
];

String encodeYtVideos(List<YtVideo> videos) =>
    jsonEncode(videos.map((v) => v.toJson()).toList());

/// Decodes the saved list. Returns null when nothing was ever saved
/// (or the saved value is unreadable) so the caller seeds defaults;
/// a saved empty list decodes to [] and stays empty.
List<YtVideo>? decodeYtVideos(String? raw) {
  if (raw == null) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return decoded
        .whereType<Map>()
        .map((m) => YtVideo.fromJson(Map<String, dynamic>.from(m)))
        .where((v) => v.id.isNotEmpty)
        .toList();
  } catch (_) {
    return null;
  }
}


/// Account sync decision for the YouTube list. The server copy is
/// the account's list; the local uid-scoped copy is the offline
/// cache. [dirty] means local edits happened while offline and have
/// not reached the server yet — those win and get uploaded.
enum YtSyncAction { useServer, uploadLocal }

YtSyncAction decideYtSync({required bool serverExists, required bool dirty}) =>
    (serverExists && !dirty) ? YtSyncAction.useServer : YtSyncAction.uploadLocal;

/// Three-way merge for dirty local edits. [baseIds] are the ids
/// last synced with the server: an id in base but missing locally
/// was intentionally deleted here and must NOT be resurrected from
/// the server copy (the old plain union brought deletions back).
/// Local order/titles win for items kept locally; genuine server
/// additions (not in base, not local) are appended. When base is
/// unknown (legacy install), local wins outright so a deletion
/// still sticks.
List<YtVideo> mergeYtVideos(List<YtVideo> server, List<YtVideo> local,
    {Set<String>? baseIds}) {
  if (baseIds == null) return [...local];
  final localIds = local.map((v) => v.id).toSet();
  final serverAdditions = server
      .where((v) => !baseIds.contains(v.id) && !localIds.contains(v.id));
  return [...local, ...serverAdditions];
}

/// Parses the GET /me/youtube-list payload. Returns null when the
/// account has no server list yet (first sync = upload local).
List<YtVideo>? parseServerYtVideos(Map<String, dynamic> payload) {
  if (payload['exists'] != true) return null;
  final raw = payload['videos'];
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((m) => YtVideo.fromJson(Map<String, dynamic>.from(m)))
      .where((v) => v.id.isNotEmpty)
      .toList();
}

/// Adds [video] at the end; returns null when it is already listed.
List<YtVideo>? addYtVideo(List<YtVideo> videos, YtVideo video) {
  if (videos.any((v) => v.id == video.id)) return null;
  return [...videos, video];
}

List<YtVideo> removeYtVideo(List<YtVideo> videos, String id) =>
    videos.where((v) => v.id != id).toList();

/// The student's own title replaces both language titles.
List<YtVideo> editYtVideo(
        List<YtVideo> videos, String id, String title, String channel) =>
    videos
        .map((v) => v.id == id
            ? v.copyWith(titleAr: title, titleFr: title, channel: channel)
            : v)
        .toList();

/// Moves the item at [oldIndex] to final position [newIndex]
/// (onReorderItem semantics: index already adjusted for removal).
List<YtVideo> reorderYtVideos(
    List<YtVideo> videos, int oldIndex, int newIndex) {
  final list = [...videos];
  if (oldIndex < 0 || oldIndex >= list.length) return list;
  final target = newIndex.clamp(0, list.length - 1);
  final item = list.removeAt(oldIndex);
  list.insert(target, item);
  return list;
}

List<YtVideo> filterYtVideos(List<YtVideo> videos, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return videos;
  return videos
      .where((v) =>
          v.titleAr.toLowerCase().contains(q) ||
          v.titleFr.toLowerCase().contains(q) ||
          v.channel.toLowerCase().contains(q) ||
          v.tag.toLowerCase().contains(q))
      .toList();
}

/// Builds a list entry from a YouTube oEmbed response
/// (title / author_name / thumbnail_url). A manual title wins.
YtVideo ytVideoFromOEmbed(String id, Map<String, dynamic>? oembed,
    {String manualTitle = ''}) {
  final fetched = (oembed?['title'] as String?)?.trim() ?? '';
  final title = manualTitle.trim().isNotEmpty
      ? manualTitle.trim()
      : (fetched.isNotEmpty ? fetched : 'YouTube');
  return YtVideo(
    id: id,
    titleAr: title,
    titleFr: title,
    channel: (oembed?['author_name'] as String?)?.trim() ?? '',
    thumbnailUrl: oembed?['thumbnail_url'] as String?,
  );
}

/// Converts one entry of the student's YouTube list into a playable
/// queue track (audio streamed in background, see youtube_audio.dart).
MusicTrack ytVideoToTrack(YtVideo video, {required bool isAr}) => MusicTrack(
      path: video.id,
      name: video.title(isAr),
      artist: video.channel,
      album: 'YouTube',
      source: 'youtube',
      artworkUrl: video.thumbnail,
    );

/// Next queue index for playback, or null when playback should stop.
/// Pure queue rule shared by local and YouTube queues: repeat-one
/// restarts (same index) on auto-advance, repeat-all wraps, shuffle
/// picks a different index via [randomBelow].
int? nextQueueIndex({
  required int length,
  required int? current,
  required bool auto,
  required MusicRepeatMode repeatMode,
  required bool shuffle,
  required int Function(int max) randomBelow,
}) {
  if (length == 0) return null;
  if (auto && repeatMode == MusicRepeatMode.one && current != null) {
    return current;
  }
  if (shuffle) {
    if (length < 2) return 0;
    var next = randomBelow(length);
    while (next == current) {
      next = randomBelow(length);
    }
    return next;
  }
  final next = (current ?? -1) + 1;
  if (next >= length) {
    if (auto && repeatMode != MusicRepeatMode.all) return null;
    return 0;
  }
  return next;
}

/// Previous queue index (wraps to the end), shuffle-aware.
int? previousQueueIndex({
  required int length,
  required int? current,
  required bool shuffle,
  required int Function(int max) randomBelow,
}) {
  if (length == 0) return null;
  if (shuffle) {
    if (length < 2) return 0;
    var prev = randomBelow(length);
    while (prev == current) {
      prev = randomBelow(length);
    }
    return prev;
  }
  final index = current ?? 0;
  return index - 1 < 0 ? length - 1 : index - 1;
}
