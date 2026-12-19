import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'music_logic.dart';

/// Why a YouTube track could not be resolved/played. The UI maps
/// these to friendly FR/AR messages — raw exception text is never
/// shown to the student.
enum YoutubeAudioError {
  noConnection,
  unavailable, // private / removed / age-restricted / purchase
  live, // live streams have no direct audio stream here
  extractionFailed, // YouTube changed something / anti-bot
  invalidLink,
}

class YoutubeAudioException implements Exception {
  final YoutubeAudioError kind;
  const YoutubeAudioException(this.kind);
  @override
  String toString() => 'YoutubeAudioException($kind)';
}

/// Friendly message for [kind] in the app language.
String youtubeAudioErrorMessage(YoutubeAudioError kind, {required bool isAr}) {
  return switch (kind) {
    YoutubeAudioError.noConnection => isAr
        ? 'ما فماش connexion. YouTube يلزم انترنت، تأكد وعاود.'
        : 'Pas de connexion. YouTube demande internet, vérifie et réessaie.',
    YoutubeAudioError.unavailable => isAr
        ? 'الفيديو هذا ما ينجمش يتلعب (خاص ولا مقيّد ولا تنحّى). جرّب فيديو آخر.'
        : 'Cette vidéo ne peut pas être lue (privée, restreinte ou retirée). Essaie-en une autre.',
    YoutubeAudioError.live => isAr
        ? 'هذا بث مباشر (live)، ما يتلعبش هنا. اختار فيديو مسجّل.'
        : "C'est un direct (live), il ne se lit pas ici. Choisis une vidéo enregistrée.",
    YoutubeAudioError.extractionFailed => isAr
        ? 'ما نجمناش نجيبو الصوت من YouTube توا. عاود جرّب، ولا شغّل من تليفونك.'
        : "Impossible de récupérer l'audio YouTube pour le moment. Réessaie, ou lance un morceau du téléphone.",
    YoutubeAudioError.invalidLink => isAr
        ? 'الرابط هذا ما هوش رابط فيديو YouTube صحيح.'
        : "Ce lien n'est pas un lien vidéo YouTube valide.",
  };
}

/// A resolved, directly playable YouTube audio stream.
class YoutubeResolvedAudio {
  final String videoId;
  final String title;
  final String channel;
  final Duration? duration;
  final String thumbnailUrl;
  final Uri streamUrl;
  final DateTime expiresAt;

  const YoutubeResolvedAudio({
    required this.videoId,
    required this.title,
    required this.channel,
    required this.duration,
    required this.thumbnailUrl,
    required this.streamUrl,
    required this.expiresAt,
  });

  bool get isFresh => DateTime.now().isBefore(expiresAt);
}

/// One YouTube search result (metadata only, no stream yet).
class YoutubeSearchResult {
  final String id;
  final String title;
  final String channel;
  final Duration? duration;

  const YoutubeSearchResult({
    required this.id,
    required this.title,
    required this.channel,
    required this.duration,
  });

  String get thumbnail => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

  YtVideo toYtVideo() => YtVideo(
        id: id,
        titleAr: title,
        titleFr: title,
        channel: channel,
      );

  MusicTrack toTrack() => MusicTrack(
        path: id,
        name: title,
        artist: channel,
        album: 'YouTube',
        durationMs: duration?.inMilliseconds ?? 0,
        source: 'youtube',
        artworkUrl: thumbnail,
      );
}

/// Parses a "1:02:03" / "3:45" duration label. Pure, unit-tested.
Duration? parseYoutubeDurationLabel(String? label) {
  final text = label?.trim() ?? '';
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  var seconds = 0;
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0) return null;
    seconds = seconds * 60 + value;
  }
  return Duration(seconds: seconds);
}

/// Extracts search results from a YouTube results page HTML
/// (ytInitialData). Live streams (no duration label) are skipped:
/// they cannot play here and would be dead taps. Pure, unit-tested.
///
/// This exists because youtube_explode_dart 3.1.0 search currently
/// crashes against YouTube's current page format; extraction of the
/// audio stream itself still goes through youtube_explode_dart.
List<YoutubeSearchResult> parseYoutubeSearchHtml(String html,
    {int limit = 20}) {
  final match = RegExp(r'var ytInitialData = (\{.*?\});</script>', dotAll: true)
      .firstMatch(html);
  if (match == null) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(match.group(1)!);
  } catch (_) {
    return const [];
  }
  final results = <YoutubeSearchResult>[];
  final seen = <String>{};

  String? firstRunText(Object? node) {
    if (node is Map) {
      final runs = node['runs'];
      if (runs is List && runs.isNotEmpty && runs.first is Map) {
        return (runs.first as Map)['text'] as String?;
      }
      return node['simpleText'] as String?;
    }
    return null;
  }

  void walk(Object? node) {
    if (results.length >= limit) return;
    if (node is Map) {
      final renderer = node['videoRenderer'];
      if (renderer is Map) {
        final id = renderer['videoId'] as String?;
        final duration =
            parseYoutubeDurationLabel(firstRunText(renderer['lengthText']));
        if (id != null &&
            parseYouTubeVideoId(id) == id &&
            duration != null &&
            seen.add(id)) {
          results.add(YoutubeSearchResult(
            id: id,
            title: firstRunText(renderer['title']) ?? 'YouTube',
            channel: firstRunText(renderer['ownerText']) ??
                firstRunText(renderer['shortBylineText']) ??
                '',
            duration: duration,
          ));
        }
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final value in node) {
        walk(value);
      }
    }
  }

  walk(decoded);
  return results;
}

/// Resolves YouTube links/ids to direct audio streams and searches
/// YouTube without an API key. Stream URLs expire after a few
/// hours, so they are cached briefly and re-resolved on demand.

/// Public fallback resolvers, tried only after Innertube and
/// youtube_explode fail. Instances come and go; keep this list in
/// one place. Short timeouts so a dead instance never stalls play.
const pipedInstances = <String>[
  'pipedapi.kavin.rocks',
  'api.piped.private.coffee',
  'pipedapi.leptons.xyz',
];
const invidiousInstances = <String>[
  'inv.nadeko.net',
  'invidious.nerdvpn.de',
  'invidious.privacyredirect.com',
];

/// Picks the best audio-only stream URL from an Innertube player
/// response. Pure, unit-tested.
({Uri url, String title, String channel, Duration? duration, bool isLive})?
    parseInnertubePlayer(Map<String, dynamic> data) {
  final details = data['videoDetails'];
  if (details is! Map) return null;
  final isLive = details['isLiveContent'] == true &&
      (details['isLive'] == true || data['playabilityStatus']?['status'] != 'OK');
  final formats = data['streamingData']?['adaptiveFormats'];
  if (formats is! List) return null;
  Map? best;
  for (final f in formats.whereType<Map>()) {
    final mime = '${f['mimeType'] ?? ''}';
    final url = '${f['url'] ?? ''}';
    if (!mime.startsWith('audio/') || url.isEmpty) continue;
    if (best == null ||
        (f['bitrate'] as num? ?? 0) > (best['bitrate'] as num? ?? 0)) {
      best = f;
    }
  }
  if (best == null) return null;
  final len = int.tryParse('${details['lengthSeconds'] ?? ''}');
  return (
    url: Uri.parse('${best['url']}'),
    title: '${details['title'] ?? ''}',
    channel: '${details['author'] ?? ''}',
    duration: len == null ? null : Duration(seconds: len),
    isLive: isLive,
  );
}

/// Best audio URL from a Piped /streams response. Pure, tested.
Uri? parsePipedAudio(Map<String, dynamic> data) {
  final streams = data['audioStreams'];
  if (streams is! List) return null;
  Map? best;
  for (final f in streams.whereType<Map>()) {
    final url = '${f['url'] ?? ''}';
    if (url.isEmpty) continue;
    if (best == null ||
        (f['bitrate'] as num? ?? 0) > (best['bitrate'] as num? ?? 0)) {
      best = f;
    }
  }
  return best == null ? null : Uri.parse('${best['url']}');
}

/// Best audio URL from an Invidious /api/v1/videos response. Tested.
Uri? parseInvidiousAudio(Map<String, dynamic> data) {
  final formats = data['adaptiveFormats'];
  if (formats is! List) return null;
  Map? best;
  for (final f in formats.whereType<Map>()) {
    final type = '${f['type'] ?? ''}';
    final url = '${f['url'] ?? ''}';
    if (!type.startsWith('audio/') || url.isEmpty) continue;
    final br = int.tryParse('${f['bitrate'] ?? ''}') ?? 0;
    final bestBr = int.tryParse('${best?['bitrate'] ?? ''}') ?? 0;
    if (best == null || br > bestBr) best = f;
  }
  return best == null ? null : Uri.parse('${best['url']}');
}

class YoutubeAudioService {
  YoutubeExplode? _yt;
  final Map<String, YoutubeResolvedAudio> _cache = {};

  YoutubeExplode get _client => _yt ??= YoutubeExplode();

  /// How long a resolved stream URL is trusted before re-resolving.
  static const cacheTtl = Duration(hours: 2);

  void invalidate(String videoId) => _cache.remove(videoId);

  String? _visitorData;

  static const _visionUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  /// visitorData from the watch page: without it YouTube answers
  /// LOGIN_REQUIRED ("confirm you're not a bot") for many videos,
  /// notably long lofi mixes. Cached for the session.
  Future<String?> _fetchVisitorData(String videoId) async {
    if (_visitorData != null) return _visitorData;
    try {
      final r = await http.get(
        Uri.https('www.youtube.com', '/watch', {'v': videoId}),
        headers: const {
          'User-Agent': _visionUa,
          'Accept-Language': 'en-US',
        },
      ).timeout(const Duration(seconds: 15));
      final m = RegExp(r'"visitorData":"([^"]+)"').firstMatch(r.body);
      _visitorData = m?.group(1);
    } catch (_) {}
    return _visitorData;
  }

  /// Primary resolver: Innertube VISIONOS client (the client yt-dlp
  /// defaults to; no JS player / PO token needed) + visitorData.
  /// Verified live 2026-12-19: lofi mix 8b3fqIBrNW0 resolves and
  /// the stream answers range GET 206, where every youtube_explode
  /// client got 403/unplayable.
  Future<YoutubeResolvedAudio?> _resolveVisionOs(String videoId) async {
    final visitor = await _fetchVisitorData(videoId);
    final r = await http
        .post(
          Uri.https('www.youtube.com', '/youtubei/v1/player',
              {'prettyPrint': 'false'}),
          headers: const {
            'Content-Type': 'application/json',
            'User-Agent': _visionUa,
            'X-YouTube-Client-Name': '101',
            'X-YouTube-Client-Version': '1.02',
            'Origin': 'https://www.youtube.com',
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'VISIONOS',
                'clientVersion': '1.02',
                'deviceMake': 'Apple',
                'deviceModel': 'RealityDevice17,1',
                'userAgent': _visionUa,
                'osName': 'visionOS',
                'osVersion': '26.5.23O471',
                'hl': 'en',
                'gl': 'US',
                if (visitor != null) 'visitorData': visitor,
              },
            },
            'videoId': videoId,
            'playbackContext': {
              'contentPlaybackContext': {
                'html5Preference': 'HTML5_PREF_WANTS',
              },
            },
            'contentCheckOk': true,
            'racyCheckOk': true,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return null;
    final data = jsonDecode(r.body);
    if (data is! Map<String, dynamic>) return null;
    final status = data['playabilityStatus']?['status'];
    final parsed = parseInnertubePlayer(data);
    if (parsed == null) {
      if (status == 'UNPLAYABLE' &&
          '${data['videoDetails']?['isLiveContent']}' == 'true') {
        throw const YoutubeAudioException(YoutubeAudioError.live);
      }
      return null;
    }
    if (parsed.isLive) {
      throw const YoutubeAudioException(YoutubeAudioError.live);
    }
    return YoutubeResolvedAudio(
      videoId: videoId,
      title: parsed.title,
      channel: parsed.channel,
      duration: parsed.duration,
      thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
      streamUrl: parsed.url,
      expiresAt: DateTime.now().add(cacheTtl),
    );
  }

  /// Last-resort public resolvers (Piped, then Invidious). Each gets
  /// a short timeout; all failing just falls through to the
  /// friendly error. Metadata comes from oEmbed-free defaults: the
  /// caller keeps the list title when these are empty.
  Future<Uri?> _resolveViaPublicInstances(String videoId) async {
    for (final host in pipedInstances) {
      try {
        final r = await http
            .get(Uri.https(host, '/streams/$videoId'))
            .timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) continue;
        final data = jsonDecode(r.body);
        if (data is Map<String, dynamic>) {
          final url = parsePipedAudio(data);
          if (url != null) return url;
        }
      } catch (_) {}
    }
    for (final host in invidiousInstances) {
      try {
        final r = await http
            .get(Uri.https(host, '/api/v1/videos/$videoId'))
            .timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) continue;
        final data = jsonDecode(r.body);
        if (data is Map<String, dynamic>) {
          final url = parseInvidiousAudio(data);
          if (url != null) return url;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<YoutubeResolvedAudio> resolve(String videoId,
      {bool forceRefresh = false}) async {
    if (parseYouTubeVideoId(videoId) != videoId) {
      throw const YoutubeAudioException(YoutubeAudioError.invalidLink);
    }
    final cached = _cache[videoId];
    if (!forceRefresh && cached != null && cached.isFresh) return cached;
    // 1) Innertube VISIONOS + visitorData (works where the
    //    youtube_explode clients get 403, e.g. long lofi mixes).
    try {
      final vision = await _resolveVisionOs(videoId);
      if (vision != null) {
        _cache[videoId] = vision;
        return vision;
      }
    } on YoutubeAudioException {
      rethrow;
    } catch (_) {
      // fall through to the other resolvers
    }
    try {
      final video = await _client.videos.get(videoId).timeout(
            const Duration(seconds: 25),
          );
      if (video.isLive) {
        throw const YoutubeAudioException(YoutubeAudioError.live);
      }
      // YouTube regularly breaks one client or flags an IP for one
      // of them; try the known clients in turn before giving up.
      StreamManifest? manifest;
      Object? lastError;
      for (final ytClient in [
        YoutubeApiClient.androidSdkless,
        YoutubeApiClient.androidVr,
        YoutubeApiClient.ios,
        YoutubeApiClient.android,
        YoutubeApiClient.tv,
        YoutubeApiClient.mweb,
      ]) {
        try {
          manifest = await _client.videos.streamsClient.getManifest(videoId,
              ytClients: [ytClient]).timeout(const Duration(seconds: 20));
          if (manifest.audioOnly.isNotEmpty) break;
        } catch (e) {
          lastError = e;
          manifest = null;
        }
      }
      if (manifest == null) {
        // 3) Public Piped/Invidious instances as last resort.
        final publicUrl = await _resolveViaPublicInstances(videoId);
        if (publicUrl != null) {
          final resolved = YoutubeResolvedAudio(
            videoId: videoId,
            title: video.title,
            channel: video.author,
            duration: video.duration,
            thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
            streamUrl: publicUrl,
            expiresAt: DateTime.now().add(cacheTtl),
          );
          _cache[videoId] = resolved;
          return resolved;
        }
        // Preserve the most specific failure for the friendly map.
        if (lastError is VideoUnavailableException ||
            lastError is VideoUnplayableException ||
            lastError is SocketException ||
            lastError is TimeoutException) {
          throw lastError!;
        }
        throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
      }
      if (manifest.audioOnly.isEmpty) {
        throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
      }
      final stream = manifest.audioOnly.withHighestBitrate();
      final resolved = YoutubeResolvedAudio(
        videoId: videoId,
        title: video.title,
        channel: video.author,
        duration: video.duration,
        thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        streamUrl: stream.url,
        expiresAt: DateTime.now().add(cacheTtl),
      );
      _cache[videoId] = resolved;
      return resolved;
    } on YoutubeAudioException {
      rethrow;
    } on VideoUnavailableException {
      throw const YoutubeAudioException(YoutubeAudioError.unavailable);
    } on VideoUnplayableException catch (e) {
      final text = e.toString().toLowerCase();
      throw YoutubeAudioException(
        text.contains('live')
            ? YoutubeAudioError.live
            : YoutubeAudioError.unavailable,
      );
    } on SocketException {
      throw const YoutubeAudioException(YoutubeAudioError.noConnection);
    } on TimeoutException {
      throw const YoutubeAudioException(YoutubeAudioError.noConnection);
    } on http.ClientException {
      throw const YoutubeAudioException(YoutubeAudioError.noConnection);
    } catch (_) {
      throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
    }
  }

  /// Real YouTube search, no API key. Throws [YoutubeAudioException]
  /// with a friendly kind on failure.
  Future<List<YoutubeSearchResult>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final response = await http.get(
        Uri.https('www.youtube.com', '/results', {'search_query': q}),
        headers: const {
          'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
          'Accept-Language': 'fr,ar;q=0.8,en;q=0.6',
        },
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
      }
      final results = parseYoutubeSearchHtml(response.body);
      if (results.isEmpty) {
        throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
      }
      return results;
    } on YoutubeAudioException {
      rethrow;
    } on SocketException {
      throw const YoutubeAudioException(YoutubeAudioError.noConnection);
    } on TimeoutException {
      throw const YoutubeAudioException(YoutubeAudioError.noConnection);
    } on http.ClientException {
      throw const YoutubeAudioException(YoutubeAudioError.noConnection);
    } catch (_) {
      throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
    }
  }

  void dispose() {
    _yt?.close();
    _yt = null;
    _cache.clear();
  }
}
