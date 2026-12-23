import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'music_logic.dart';

/// Why a YouTube track could not be resolved/played. The UI maps
/// these to friendly FR/AR messages — raw exception text is never
/// shown to the student.
/// Headers every googlevideo playback request must carry. Without a
/// browser-like User-Agent, ExoPlayer/mpv default agents get 403/503
/// from googlevideo intermittently (root cause of 'sometimes fails'
/// on Android + Linux + Windows while extraction itself succeeded).
const youtubePlaybackHeaders = <String, String>{
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
  'Accept': '*/*',
};

enum YoutubeAudioError {
  noConnection,
  unavailable, // private / removed / age-restricted / purchase
  live, // live streams have no direct audio stream here
  extractionFailed, // YouTube changed something / anti-bot
  invalidLink,

  /// Extraction worked but googlevideo refused the actual stream /
  /// download request (HTTP 403/404/410/429/5xx from ExoPlayer or
  /// from the download request). Distinct from [streamStalled]:
  /// the server answered, it just said no.
  streamRejected,

  /// Extraction worked and nothing refused us, but the position
  /// never advanced (or download bytes stopped arriving): the
  /// stream stalled in buffering. This is the Sia « Snowman »
  /// (UWCwaMY6Uo4) phone failure — resolved fine, never played.
  streamStalled,
}

/// Stable diagnostic code for logcat. Codes only — signed
/// googlevideo URLs are never logged.
String youtubeAudioErrorLogCode(YoutubeAudioError kind) => switch (kind) {
      YoutubeAudioError.noConnection => 'YT_NO_CONNECTION',
      YoutubeAudioError.unavailable => 'YT_UNAVAILABLE',
      YoutubeAudioError.live => 'YT_LIVE',
      YoutubeAudioError.extractionFailed => 'YT_EXTRACTION_FAILED',
      YoutubeAudioError.invalidLink => 'YT_INVALID_LINK',
      YoutubeAudioError.streamRejected => 'YT_STREAM_REJECTED',
      YoutubeAudioError.streamStalled => 'YT_STREAM_STALLED',
    };

/// How one playback / download attempt failed, for diagnostics and
/// for picking the friendly message. [rejected] = googlevideo
/// answered with an HTTP error; [stalled] = no answer / no
/// progress within the bound; [other] = anything else.
enum YoutubeFailureKind { rejected, stalled, other }

extension YoutubeFailureKindLog on YoutubeFailureKind {
  String get logCode => switch (this) {
        YoutubeFailureKind.rejected => 'YT_STREAM_REJECTED',
        YoutubeFailureKind.stalled => 'YT_STREAM_STALLED',
        YoutubeFailureKind.other => 'YT_PLAYBACK_FAILED',
      };

  YoutubeAudioError get audioError => switch (this) {
        YoutubeFailureKind.rejected => YoutubeAudioError.streamRejected,
        YoutubeFailureKind.stalled => YoutubeAudioError.streamStalled,
        YoutubeFailureKind.other => YoutubeAudioError.extractionFailed,
      };
}

/// Classifies a player / HTTP failure. Pure, unit-tested.
///
/// ExoPlayer surfaces a googlevideo refusal as a PlayerException
/// whose message carries e.g. `InvalidResponseCodeException:
/// Response code: 403`; a stall surfaces as our own no-progress
/// timeout. Keeping the two apart is what tells us whether to
/// rotate clients (rejected) or download-then-play (stalled).
YoutubeFailureKind classifyYoutubeFailure(Object? error) {
  if (error == null) return YoutubeFailureKind.other;
  if (error is YoutubeAudioException) {
    return switch (error.kind) {
      YoutubeAudioError.streamRejected => YoutubeFailureKind.rejected,
      YoutubeAudioError.streamStalled => YoutubeFailureKind.stalled,
      _ => YoutubeFailureKind.other,
    };
  }
  if (error is TimeoutException) return YoutubeFailureKind.stalled;
  final text = error.toString().toLowerCase();
  if (text.contains('no progress') ||
      text.contains('timed out') ||
      text.contains('timeout') ||
      text.contains('stalled')) {
    return YoutubeFailureKind.stalled;
  }
  if (RegExp(r'(response code|http(?: status)?|status code)[: ]+'
          r'(400|401|403|404|405|410|416|429|500|502|503|504)\b')
      .hasMatch(text)) {
    return YoutubeFailureKind.rejected;
  }
  // A bare ExoPlayer "Source error" is not proof of refusal (it
  // also covers network IO failures), so it stays [other] unless
  // an HTTP response code above already proved the rejection.
  if (text.contains('invalidresponsecode') || text.contains('httpdatasource')) {
    return YoutubeFailureKind.rejected;
  }
  return YoutubeFailureKind.other;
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
    YoutubeAudioError.streamRejected => isAr
        ? 'YouTube رفض يبعث الصوت توا. عاود جرّب بعد شوية، ولا اختار فيديو آخر.'
        : "YouTube a refusé d'envoyer l'audio pour le moment. Réessaie dans un instant, ou choisis une autre vidéo.",
    YoutubeAudioError.streamStalled => isAr
        ? 'الصوت وقف وهو يتحضّر وما بداش. عاود جرّب، ولا شغّل من تليفونك.'
        : "L'audio s'est arrêté pendant la préparation et n'a pas démarré. Réessaie, ou lance un morceau du téléphone.",
  };
}

/// One audio format of a resolved video. Keeping itag/mime (not
/// just the URL) is what lets the Android download fallback pick
/// itag 140 M4A specifically instead of saving WebM bytes into a
/// `.m4a` file.
class YoutubeStreamCandidate {
  final Uri url;
  final int? itag;
  final String mimeType;
  final int bitrate;

  /// Declared file size when the resolver knows it (Innertube
  /// contentLength / googlevideo `clen=`). Enables the chunked
  /// download that avoids googlevideo throttling.
  final int? contentLength;

  const YoutubeStreamCandidate({
    required this.url,
    this.itag,
    this.mimeType = '',
    this.bitrate = 0,
    this.contentLength,
  });

  /// Candidate derived from a bare URL: googlevideo URLs carry
  /// `itag=` and `mime=` query parameters.
  factory YoutubeStreamCandidate.fromUrl(Uri url) => YoutubeStreamCandidate(
        url: url,
        itag: int.tryParse(url.queryParameters['itag'] ?? ''),
        mimeType: url.queryParameters['mime'] ?? '',
        contentLength: int.tryParse(url.queryParameters['clen'] ?? ''),
      );

  int? get effectiveItag =>
      itag ?? int.tryParse(url.queryParameters['itag'] ?? '');

  bool get isItag140 => effectiveItag == 140;

  int? get effectiveContentLength =>
      contentLength ?? int.tryParse(url.queryParameters['clen'] ?? '');

  bool get isM4a =>
      isItag140 ||
      mimeType.contains('audio/mp4') ||
      (url.queryParameters['mime'] ?? '').contains('audio/mp4');
}

/// Picks the download candidate: itag 140 first, then any other
/// M4A/AAC format. Returns null when only WebM/Opus is on offer —
/// downloading that as `.m4a` would produce a file ExoPlayer may
/// refuse, so the caller re-resolves instead. Pure, unit-tested.
YoutubeStreamCandidate? pickYoutubeM4aCandidate(
    Iterable<YoutubeStreamCandidate> candidates) {
  YoutubeStreamCandidate? m4a;
  for (final candidate in candidates) {
    if (candidate.isItag140) return candidate;
    m4a ??= candidate.isM4a ? candidate : null;
  }
  return m4a;
}

/// Download-then-play is only for short tracks: a 4-hour mix at
/// itag-140 bitrate would be hundreds of MB on the phone. Unknown
/// duration is not eligible (it might be that mix). Pure, tested.
const youtubeDownloadMaxDuration = Duration(minutes: 20);

bool youtubeDownloadFallbackEligible(Duration? duration) =>
    duration != null &&
    duration > Duration.zero &&
    duration <= youtubeDownloadMaxDuration;

/// A resolved, directly playable YouTube audio stream.
class YoutubeResolvedAudio {
  final String videoId;
  final String title;
  final String channel;
  final Duration? duration;
  final String thumbnailUrl;
  final Uri streamUrl;

  /// Every audio format URL for this video, best first. Individual
  /// googlevideo hosts intermittently answer 503 for one format
  /// while another format of the same video works (verified live
  /// 2026-12-21 on long study mixes), so the player tries each
  /// candidate before giving up instead of trusting one URL.
  final List<Uri> candidateUrls;

  /// Same formats as [candidateUrls], with itag/mime kept.
  final List<YoutubeStreamCandidate> candidates;
  final DateTime expiresAt;

  const YoutubeResolvedAudio({
    required this.videoId,
    required this.title,
    required this.channel,
    required this.duration,
    required this.thumbnailUrl,
    required this.streamUrl,
    this.candidateUrls = const [],
    this.candidates = const [],
    required this.expiresAt,
  });

  List<Uri> get urls => candidateUrls.isNotEmpty ? candidateUrls : [streamUrl];

  /// Formats with metadata; derived from the bare URLs when the
  /// resolver did not supply any (public instances).
  List<YoutubeStreamCandidate> get streamCandidates => candidates.isNotEmpty
      ? candidates
      : [for (final url in urls) YoutubeStreamCandidate.fromUrl(url)];

  /// itag 140 (or other M4A) candidate for download-then-play.
  YoutubeStreamCandidate? get m4aCandidate =>
      pickYoutubeM4aCandidate(streamCandidates);

  bool get isFresh => DateTime.now().isBefore(expiresAt);
}

/// Offline copy naming: `<videoId>.m4a` + `<videoId>.json`
/// sidecar (title/channel/duration/thumbnail) in app storage, so
/// the local list can show it with a YouTube badge after a restart
/// and deleting the row deletes both files. The YouTube list entry
/// itself is separate: removing it never deletes the offline copy.
String youtubeOfflineFileName(String videoId) => '$videoId.m4a';
String youtubeOfflineSidecarName(String videoId) => '$videoId.json';

/// Sidecar metadata for one offline YouTube download.
class YoutubeOfflineMetadata {
  final String videoId;
  final String title;
  final String channel;
  final int durationMs;
  final String artworkUrl;
  final int downloadedAtSeconds;

  const YoutubeOfflineMetadata({
    required this.videoId,
    required this.title,
    this.channel = '',
    this.durationMs = 0,
    this.artworkUrl = '',
    this.downloadedAtSeconds = 0,
  });

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'channel': channel,
        'durationMs': durationMs,
        'artworkUrl': artworkUrl,
        'downloadedAtSeconds': downloadedAtSeconds,
      };

  static YoutubeOfflineMetadata? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final videoId = raw['videoId']?.toString() ?? '';
    if (parseYouTubeVideoId(videoId) != videoId) return null;
    return YoutubeOfflineMetadata(
      videoId: videoId,
      title: raw['title']?.toString() ?? 'YouTube',
      channel: raw['channel']?.toString() ?? '',
      durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
      artworkUrl: raw['artworkUrl']?.toString() ?? '',
      downloadedAtSeconds: (raw['downloadedAtSeconds'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Hard cap for one offline download. 20 min of itag 140
/// (~128 kbps) is ~19 MB; 40 MB leaves headroom without letting a
/// misreported duration fill the phone.
const youtubeDownloadMaxBytes = 40 * 1024 * 1024;

/// Smallest plausible M4A: anything tinier is an error page or a
/// truncated stub, never a song.
const youtubeDownloadMinBytes = 32 * 1024;

/// Writes download [chunks] to [partFile] (the `.part` file),
/// enforcing an idle timeout (bytes stopped = stalled), a size
/// cap, and the expected length when the server declared one.
/// Throws [YoutubeAudioException] with streamStalled /
/// extractionFailed; the caller deletes the `.part` on failure
/// and renames it to `.m4a` only after this returns. The byte
/// count is returned. IO-only, unit-tested with a temp dir.
Future<int> writeYoutubeDownloadPart(
  Stream<List<int>> chunks,
  File partFile, {
  int? expectedBytes,
  int maxBytes = youtubeDownloadMaxBytes,
  Duration idleTimeout = const Duration(seconds: 20),
  void Function(double progress)? onProgress,
}) async {
  final sink = partFile.openWrite();
  var received = 0;
  var lastReported = -1;
  try {
    await for (final chunk in chunks.timeout(idleTimeout)) {
      received += chunk.length;
      if (received > maxBytes) {
        throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
      }
      sink.add(chunk);
      if (expectedBytes != null && expectedBytes > 0 && onProgress != null) {
        final percent = (received * 100 ~/ expectedBytes).clamp(0, 100);
        if (percent != lastReported) {
          lastReported = percent;
          onProgress(received / expectedBytes);
        }
      }
    }
    await sink.flush();
  } on TimeoutException {
    throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
  } finally {
    await sink.close();
  }
  if (received < youtubeDownloadMinBytes ||
      (expectedBytes != null &&
          expectedBytes > 0 &&
          received != expectedBytes)) {
    throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
  }
  return received;
}

/// Chunk size for the ranged download below.
const youtubeDownloadChunkBytes = 1024 * 1024;

/// Downloads [candidate] (itag 140 M4A) to [destination] via a
/// `.part` sibling, then renames it into place. A refused request
/// (403/503/…) throws streamRejected, stopped bytes throw
/// streamStalled — the same distinction as streaming. On any
/// failure the `.part` is removed and a previous good copy at
/// [destination] is left untouched.
///
/// When the size is known (googlevideo `clen=`), the file is
/// fetched in 1 MB `range=` chunks, each on a fresh HTTP client:
/// a plain full GET is throttled by googlevideo to about playback
/// speed (Sia « Snowman », 2.7 MB, took 83 s from the PC), while
/// fresh-client chunks took ~5 s for the same file. Reusing one
/// client across chunks gets 403 after the first megabyte, hence
/// the fresh client per chunk. If chunked fetching fails anyway,
/// one plain full GET is tried before giving up — slow, but it is
/// the path that works everywhere.
Future<File> downloadYoutubeM4a({
  required YoutubeStreamCandidate candidate,
  required File destination,
  http.Client? client,
  void Function(double progress)? onProgress,
  void Function(String code)? onDiagnostic,
  Duration idleTimeout = const Duration(seconds: 20),
}) async {
  final partFile = File('${destination.path}.part');
  try {
    await destination.parent.create(recursive: true);
    if (await partFile.exists()) await partFile.delete();
    final total = candidate.effectiveContentLength;
    if (total != null && total > youtubeDownloadMaxBytes) {
      throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
    }
    if (total != null && total > youtubeDownloadChunkBytes) {
      try {
        await _downloadYoutubeChunked(
          candidate: candidate,
          partFile: partFile,
          total: total,
          client: client,
          onProgress: onProgress,
          idleTimeout: idleTimeout,
        );
      } on YoutubeAudioException {
        // Chunked path refused/stalled: one plain full GET.
        onDiagnostic?.call('YT_DOWNLOAD_CHUNK_FALLBACK');
        if (await partFile.exists()) await partFile.delete();
        await _downloadYoutubeWhole(
          candidate: candidate,
          partFile: partFile,
          client: client,
          onProgress: onProgress,
          idleTimeout: idleTimeout,
        );
      }
    } else {
      await _downloadYoutubeWhole(
        candidate: candidate,
        partFile: partFile,
        client: client,
        onProgress: onProgress,
        idleTimeout: idleTimeout,
      );
    }
    if (await destination.exists()) await destination.delete();
    return await partFile.rename(destination.path);
  } on YoutubeAudioException {
    rethrow;
  } on SocketException {
    throw const YoutubeAudioException(YoutubeAudioError.noConnection);
  } on http.ClientException {
    throw const YoutubeAudioException(YoutubeAudioError.noConnection);
  } finally {
    try {
      if (await partFile.exists()) await partFile.delete();
    } catch (_) {}
  }
}

void _checkDownloadResponse(http.StreamedResponse response) {
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw YoutubeAudioException(
      response.statusCode == 408
          ? YoutubeAudioError.streamStalled
          : YoutubeAudioError.streamRejected,
    );
  }
  final contentType = response.headers['content-type'] ?? '';
  if (contentType.contains('text/html') ||
      contentType.contains('application/json')) {
    // An error/consent page, not audio.
    throw const YoutubeAudioException(YoutubeAudioError.streamRejected);
  }
}

/// One plain full GET into [partFile] (throttled by googlevideo,
/// but universally accepted).
Future<void> _downloadYoutubeWhole({
  required YoutubeStreamCandidate candidate,
  required File partFile,
  http.Client? client,
  void Function(double progress)? onProgress,
  required Duration idleTimeout,
}) async {
  final ownClient = client == null;
  final effectiveClient = client ?? http.Client();
  try {
    final request = http.Request('GET', candidate.url)
      ..headers.addAll(youtubePlaybackHeaders);
    final response = await effectiveClient
        .send(request)
        .timeout(const Duration(seconds: 30), onTimeout: () {
      throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
    });
    _checkDownloadResponse(response);
    await writeYoutubeDownloadPart(
      response.stream,
      partFile,
      expectedBytes: response.contentLength,
      idleTimeout: idleTimeout,
      onProgress: onProgress,
    );
  } finally {
    if (ownClient) effectiveClient.close();
  }
}

/// Sequential 1 MB `range=` chunks into [partFile], fresh HTTP
/// client per chunk (see [downloadYoutubeM4a]). Every chunk must
/// arrive complete; a short or refused chunk throws so the
/// caller can fall back to the plain GET.
Future<void> _downloadYoutubeChunked({
  required YoutubeStreamCandidate candidate,
  required File partFile,
  required int total,
  http.Client? client,
  void Function(double progress)? onProgress,
  required Duration idleTimeout,
}) async {
  final sink = partFile.openWrite();
  var received = 0;
  try {
    while (received < total) {
      final end =
          (received + youtubeDownloadChunkBytes - 1).clamp(0, total - 1);
      final expected = end - received + 1;
      final uri = candidate.url.replace(queryParameters: {
        ...candidate.url.queryParameters,
        'range': '$received-$end',
      });
      final ownClient = client == null;
      final effectiveClient = client ?? http.Client();
      var chunkBytes = 0;
      try {
        final request = http.Request('GET', uri)
          ..headers.addAll(youtubePlaybackHeaders);
        final response = await effectiveClient
            .send(request)
            .timeout(const Duration(seconds: 30), onTimeout: () {
          throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
        });
        _checkDownloadResponse(response);
        try {
          await for (final chunk in response.stream.timeout(idleTimeout)) {
            chunkBytes += chunk.length;
            if (chunkBytes > expected) {
              throw const YoutubeAudioException(
                  YoutubeAudioError.extractionFailed);
            }
            sink.add(chunk);
          }
        } on TimeoutException {
          throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
        }
      } finally {
        if (ownClient) effectiveClient.close();
      }
      if (chunkBytes != expected) {
        throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
      }
      received += chunkBytes;
      onProgress?.call(received / total);
    }
    await sink.flush();
  } finally {
    await sink.close();
  }
  if (received != total || received < youtubeDownloadMinBytes) {
    throw const YoutubeAudioException(YoutubeAudioError.streamStalled);
  }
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
({
  Uri url,
  List<Uri> urls,
  List<YoutubeStreamCandidate> candidates,
  String title,
  String channel,
  Duration? duration,
  bool isLive
})? parseInnertubePlayer(Map<String, dynamic> data) {
  final details = data['videoDetails'];
  if (details is! Map) return null;
  final isLive = details['isLiveContent'] == true &&
      (details['isLive'] == true ||
          data['playabilityStatus']?['status'] != 'OK');
  final formats = data['streamingData']?['adaptiveFormats'];
  if (formats is! List) return null;
  final audio = formats
      .whereType<Map>()
      .where((f) =>
          '${f['mimeType'] ?? ''}'.startsWith('audio/') &&
          '${f['url'] ?? ''}'.isNotEmpty)
      .toList()
    // mp4/aac first: itag 140 plays everywhere (ExoPlayer + mpv);
    // highest-bitrate webm/opus (251) intermittently stalls in
    // buffering on long mixes. Opus stays as fallback.
    ..sort((a, b) {
      final aMp4 = '${a['mimeType']}'.contains('mp4') ? 0 : 1;
      final bMp4 = '${b['mimeType']}'.contains('mp4') ? 0 : 1;
      if (aMp4 != bMp4) return aMp4.compareTo(bMp4);
      return ((b['bitrate'] as num? ?? 0)).compareTo(a['bitrate'] as num? ?? 0);
    });
  if (audio.isEmpty) return null;
  final urls = <Uri>[];
  final candidates = <YoutubeStreamCandidate>[];
  for (final f in audio) {
    final uri = Uri.parse('${f['url']}');
    if (urls.contains(uri)) continue;
    urls.add(uri);
    candidates.add(YoutubeStreamCandidate(
      url: uri,
      itag: (f['itag'] as num?)?.toInt() ?? int.tryParse('${f['itag'] ?? ''}'),
      mimeType: '${f['mimeType'] ?? ''}',
      bitrate: (f['bitrate'] as num?)?.toInt() ?? 0,
      contentLength: int.tryParse('${f['contentLength'] ?? ''}'),
    ));
  }
  final len = int.tryParse('${details['lengthSeconds'] ?? ''}');
  return (
    url: urls.first,
    urls: urls,
    candidates: candidates,
    title: '${details['title'] ?? ''}',
    channel: '${details['author'] ?? ''}',
    duration: len == null ? null : Duration(seconds: len),
    isLive: isLive,
  );
}

/// Best audio candidate from a Piped /streams response: itag 140 /
/// M4A first (plays everywhere, downloadable), then bitrate.
/// Pure, tested.
YoutubeStreamCandidate? parsePipedCandidate(Map<String, dynamic> data) {
  final streams = data['audioStreams'];
  if (streams is! List) return null;
  final candidates = <YoutubeStreamCandidate>[
    for (final f in streams.whereType<Map>())
      if ('${f['url'] ?? ''}'.isNotEmpty)
        YoutubeStreamCandidate(
          url: Uri.parse('${f['url']}'),
          itag: (f['itag'] as num?)?.toInt() ??
              int.tryParse('${f['itag'] ?? ''}'),
          mimeType: '${f['mimeType'] ?? f['format'] ?? ''}'
                  .toUpperCase()
                  .contains('M4A')
              ? 'audio/mp4'
              : '${f['mimeType'] ?? ''}',
          bitrate: (f['bitrate'] as num?)?.toInt() ?? 0,
          contentLength: (f['contentLength'] as num?)?.toInt(),
        ),
  ];
  if (candidates.isEmpty) return null;
  final m4a = pickYoutubeM4aCandidate(candidates);
  if (m4a != null) return m4a;
  candidates.sort((a, b) => b.bitrate.compareTo(a.bitrate));
  return candidates.first;
}

/// Best audio URL from a Piped /streams response. Pure, tested.
Uri? parsePipedAudio(Map<String, dynamic> data) =>
    parsePipedCandidate(data)?.url;

/// Best audio candidate from an Invidious /api/v1/videos
/// response: itag 140 / M4A first, then bitrate. Pure, tested.
YoutubeStreamCandidate? parseInvidiousCandidate(Map<String, dynamic> data) {
  final formats = data['adaptiveFormats'];
  if (formats is! List) return null;
  final candidates = <YoutubeStreamCandidate>[
    for (final f in formats.whereType<Map>())
      if ('${f['type'] ?? ''}'.startsWith('audio/') &&
          '${f['url'] ?? ''}'.isNotEmpty)
        YoutubeStreamCandidate(
          url: Uri.parse('${f['url']}'),
          itag: int.tryParse('${f['itag'] ?? ''}'),
          mimeType: '${f['type'] ?? ''}',
          bitrate: int.tryParse('${f['bitrate'] ?? ''}') ?? 0,
          contentLength: int.tryParse('${f['clen'] ?? ''}'),
        ),
  ];
  if (candidates.isEmpty) return null;
  final m4a = pickYoutubeM4aCandidate(candidates);
  if (m4a != null) return m4a;
  candidates.sort((a, b) => b.bitrate.compareTo(a.bitrate));
  return candidates.first;
}

/// Best audio URL from an Invidious /api/v1/videos response. Tested.
Uri? parseInvidiousAudio(Map<String, dynamic> data) =>
    parseInvidiousCandidate(data)?.url;

class YoutubeAudioService {
  YoutubeExplode? _yt;
  final Map<String, YoutubeResolvedAudio> _cache = {};

  YoutubeExplode get _client => _yt ??= YoutubeExplode();

  /// How long a resolved stream URL is trusted before re-resolving.
  static const cacheTtl = Duration(hours: 2);

  void invalidate(String videoId) => _cache.remove(videoId);

  String? _visitorData;
  DateTime? _visitorFetchedAt;

  /// A stale visitorData is a common cause of LOGIN_REQUIRED
  /// ("confirm you're not a bot") after the app has been open a
  /// while; refresh it periodically and on demand.
  static const visitorTtl = Duration(minutes: 30);

  static const _visionUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  /// visitorData from the watch page: without it YouTube answers
  /// LOGIN_REQUIRED ("confirm you're not a bot") for many videos,
  /// notably long lofi mixes. Cached for the session.
  Future<String?> _fetchVisitorData(String videoId,
      {bool force = false}) async {
    final fresh = _visitorFetchedAt != null &&
        DateTime.now().difference(_visitorFetchedAt!) < visitorTtl;
    if (!force && _visitorData != null && fresh) return _visitorData;
    try {
      final r = await http.get(
        Uri.https('www.youtube.com', '/watch', {'v': videoId}),
        headers: const {
          'User-Agent': _visionUa,
          'Accept-Language': 'en-US',
        },
      ).timeout(const Duration(seconds: 8));
      final m = RegExp(r'"visitorData":"([^"]+)"').firstMatch(r.body);
      if (m != null) {
        _visitorData = m.group(1);
        _visitorFetchedAt = DateTime.now();
      }
    } catch (_) {}
    return _visitorData;
  }

  /// Innertube clients that return direct audio URLs without a JS
  /// player / PO token. VISIONOS is primary (yt-dlp's default);
  /// ANDROID_VR and IOS are verified fallbacks (2026-12-21: all
  /// three returned OK + audio formats for a long study mix where
  /// TVHTML5/MWEB were UNPLAYABLE). When one client is flagged,
  /// the next usually still works.
  static const innertubeClients = <({
    String name,
    String version,
    String clientId,
    String userAgent,
    Map<String, Object> extra,
  })>[
    (
      name: 'VISIONOS',
      version: '1.02',
      clientId: '101',
      userAgent: _visionUa,
      extra: {
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
      },
    ),
    (
      name: 'ANDROID_VR',
      version: '1.65.10',
      clientId: '28',
      userAgent:
          'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; Quest 3) gzip',
      extra: {
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'osName': 'Android',
        'osVersion': '12L',
        'androidSdkVersion': 32,
      },
    ),
    (
      name: 'IOS',
      version: '20.10.4',
      clientId: '5',
      userAgent:
          'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)',
      extra: {
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
      },
    ),
  ];

  /// Which Innertube client an attempt starts from. Attempt 0 is
  /// the normal path; the player bumps the attempt when every
  /// candidate URL of the previous resolve failed to load, so a
  /// retry hits a different client instead of the same flagged
  /// one. Pure, unit-tested.
  static int clientIndexForAttempt(int attempt) =>
      attempt.clamp(0, innertubeClients.length - 1);

  Future<YoutubeResolvedAudio?> _resolveInnertube(
      String videoId, int clientIndex) async {
    final client = innertubeClients[clientIndex];
    for (var pass = 0; pass < 2; pass++) {
      final visitor = await _fetchVisitorData(videoId, force: pass == 1);
      final r = await http
          .post(
            Uri.https('www.youtube.com', '/youtubei/v1/player',
                {'prettyPrint': 'false'}),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': client.userAgent,
              'X-YouTube-Client-Name': client.clientId,
              'X-YouTube-Client-Version': client.version,
              'Origin': 'https://www.youtube.com',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': client.name,
                  'clientVersion': client.version,
                  ...client.extra,
                  'userAgent': client.userAgent,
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
          .timeout(const Duration(seconds: 12));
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
        // LOGIN_REQUIRED usually means the cached visitorData went
        // stale: fetch a fresh one and retry this client once
        // before moving on to the next client.
        if (status == 'LOGIN_REQUIRED' && pass == 0) continue;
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
        candidateUrls: parsed.urls,
        candidates: parsed.candidates,
        expiresAt: DateTime.now().add(cacheTtl),
      );
    }
    return null;
  }

  /// Last-resort public resolvers (Piped, then Invidious). Each gets
  /// a short timeout; all failing just falls through to the
  /// friendly error. Metadata comes from oEmbed-free defaults: the
  /// caller keeps the list title when these are empty.
  Future<YoutubeStreamCandidate?> _resolveViaPublicInstances(
      String videoId) async {
    for (final host in pipedInstances) {
      try {
        final r = await http
            .get(Uri.https(host, '/streams/$videoId'))
            .timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) continue;
        final data = jsonDecode(r.body);
        if (data is Map<String, dynamic>) {
          final candidate = parsePipedCandidate(data);
          if (candidate != null) return candidate;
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
          final candidate = parseInvidiousCandidate(data);
          if (candidate != null) return candidate;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<YoutubeResolvedAudio> resolve(String videoId,
      {bool forceRefresh = false, int attempt = 0}) async {
    if (parseYouTubeVideoId(videoId) != videoId) {
      throw const YoutubeAudioException(YoutubeAudioError.invalidLink);
    }
    final cached = _cache[videoId];
    if (!forceRefresh && cached != null && cached.isFresh) return cached;
    // 1) Innertube clients + visitorData (works where the
    //    youtube_explode clients get 403, e.g. long lofi mixes).
    //    Start from the attempt's client so load-failure retries
    //    rotate instead of re-asking a flagged client.
    for (var i = clientIndexForAttempt(attempt);
        i < innertubeClients.length;
        i++) {
      try {
        final resolved = await _resolveInnertube(videoId, i);
        if (resolved != null) {
          _cache[videoId] = resolved;
          return resolved;
        }
      } on YoutubeAudioException {
        rethrow;
      } catch (_) {
        // try the next client
      }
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
        final publicCandidate = await _resolveViaPublicInstances(videoId);
        if (publicCandidate != null) {
          final resolved = YoutubeResolvedAudio(
            videoId: videoId,
            title: video.title,
            channel: video.author,
            duration: video.duration,
            thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
            streamUrl: publicCandidate.url,
            candidates: [publicCandidate],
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
      final sorted = [...manifest.audioOnly]..sort((a, b) {
          final aMp4 = a.codec.mimeType.contains('mp4') ? 0 : 1;
          final bMp4 = b.codec.mimeType.contains('mp4') ? 0 : 1;
          if (aMp4 != bMp4) return aMp4.compareTo(bMp4);
          return b.bitrate.compareTo(a.bitrate);
        });
      final resolved = YoutubeResolvedAudio(
        videoId: videoId,
        title: video.title,
        channel: video.author,
        duration: video.duration,
        thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        streamUrl: sorted.first.url,
        candidateUrls: [for (final stream in sorted) stream.url],
        candidates: [
          for (final stream in sorted)
            YoutubeStreamCandidate(
              url: stream.url,
              itag: stream.tag,
              mimeType: stream.codec.mimeType,
              bitrate: stream.bitrate.bitsPerSecond,
              contentLength: stream.size.totalBytes,
            ),
        ],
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
