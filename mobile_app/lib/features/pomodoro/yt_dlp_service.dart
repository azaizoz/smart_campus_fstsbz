import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Desktop YouTube audio through yt-dlp (system on Linux,
/// bundled yt-dlp.exe + ffmpeg.exe next to the app on Windows).
///
/// youtube_explode_dart proved unreliable on Linux (stuck
/// "Préparation de l'audio", 2026-12-21), so on Linux the app
/// shells out to yt-dlp instead: resolve the best audio stream for
/// direct playback in media_kit, or download it (M4A by default,
/// MP3 on request) into ~/Documents/MonCampus/Musique where it
/// joins the local music list. Mobile never calls this.
enum YtDlpError { missing, failed, cancelled }

class YtDlpException implements Exception {
  final YtDlpError kind;
  const YtDlpException(this.kind);
  @override
  String toString() => 'YtDlpException($kind)';
}

class YtDlpInfo {
  final String id;
  final String title;
  final String channel;
  final Duration? duration;
  final String thumbnailUrl;

  /// Direct googlevideo audio stream URL (best audio).
  final Uri streamUrl;
  final Map<String, String> httpHeaders;

  const YtDlpInfo({
    required this.id,
    required this.title,
    required this.channel,
    required this.duration,
    required this.thumbnailUrl,
    required this.streamUrl,
    this.httpHeaders = const {},
  });
}

/// Parses one yt-dlp `--newline` progress line, e.g.
/// `[download]  42.3% of  3.21MiB at  1.20MiB/s ETA 00:02`.
/// Returns 0..1, or null for non-progress lines.
double? parseYtDlpProgress(String line) {
  final match = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%').firstMatch(line);
  if (match == null) return null;
  final value = double.tryParse(match.group(1)!);
  if (value == null) return null;
  return (value / 100).clamp(0.0, 1.0);
}

/// Arguments for resolving the best audio stream + metadata.
/// Format selectors tried in order for streaming. A single
/// googlevideo URL intermittently stalls in libmpv (load never
/// completes, Sia/Mix 2026-12-21) while a fresh resolve or the
/// other container (m4a/aac vs webm/opus) plays at once, so the
/// player rotates through these instead of failing on one URL.
const ytDlpStreamFormats = <String>[
  'ba[ext=m4a]/140/ba/bestaudio',
  'ba/bestaudio',
  'ba[ext=m4a]/140/ba/bestaudio',
  'ba/bestaudio',
];

List<String> ytDlpResolveArgs(String url, {String format = 'ba/bestaudio'}) => [
      '--no-playlist',
      '--no-warnings',
      '-f',
      format,
      '-j',
      url,
    ];

/// Arguments for downloading audio into [directory].
/// M4A keeps the original AAC/opus audio (fast, no re-encode loss);
/// MP3 re-encodes through ffmpeg when the student asks for it.
List<String> ytDlpDownloadArgs(String url, String directory,
        {required bool mp3}) =>
    [
      '--no-playlist',
      '--no-warnings',
      '--newline',
      '-f',
      'ba/bestaudio',
      '-x',
      '--audio-format',
      mp3 ? 'mp3' : 'm4a',
      '--audio-quality',
      '0',
      '--embed-thumbnail',
      '--add-metadata',
      '-o',
      '$directory${Platform.pathSeparator}%(title)s [%(id)s].%(ext)s',
      '--print',
      'after_move:filepath',
      url,
    ];

/// Handle for a running download so the UI can cancel it.
class YtDlpDownload {
  Process? _process;
  bool _cancelled = false;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _process?.kill(ProcessSignal.sigterm);
  }
}

class YtDlpService {
  static String get installCommand => Platform.isWindows
      ? 'réinstalle Mon Campus (yt-dlp.exe manquant)'
      : 'sudo dnf install yt-dlp';

  /// Bundled binary next to the executable on Windows; system
  /// yt-dlp on Linux (and PATH fallback on Windows).
  static String get executable {
    if (Platform.isWindows) {
      final dir = File(Platform.resolvedExecutable).parent.path;
      final bundled = '$dir\\yt-dlp.exe';
      if (File(bundled).existsSync()) return bundled;
      return 'yt-dlp.exe';
    }
    return 'yt-dlp';
  }

  static String? get _ffmpegLocation {
    if (!Platform.isWindows) return null;
    final dir = File(Platform.resolvedExecutable).parent.path;
    return File('$dir\\ffmpeg.exe').existsSync() ? dir : null;
  }

  /// ~/Documents/MonCampus/Musique — downloaded audio lives here
  /// and is scanned into the local music list.
  static String downloadDirectory() {
    if (Platform.isWindows) {
      final profile = Platform.environment['USERPROFILE'] ?? '';
      return '$profile\\Documents\\MonCampus\\Musique';
    }
    final home = Platform.environment['HOME'] ?? '';
    return '$home/Documents/MonCampus/Musique';
  }

  /// ~/.cache/mon-campus/yt-cache — last-resort download-then-play
  /// cache for short tracks whose stream URLs keep stalling.
  static String cacheDirectory() {
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['TEMP'] ??
          '';
      return '$local\\MonCampus\\yt-cache';
    }
    final home = Platform.environment['HOME'] ?? '';
    final xdg = Platform.environment['XDG_CACHE_HOME'];
    final base =
        (xdg != null && xdg.isNotEmpty) ? xdg : '$home/.cache/mon-campus';
    return '$base/yt-cache';
  }

  Future<String?> version() async {
    try {
      final result = await Process.run(executable, ['--version'])
          .timeout(const Duration(seconds: 10));
      if (result.exitCode != 0) return null;
      final v = (result.stdout as String).trim();
      return v.isEmpty ? null : v;
    } catch (_) {
      return null;
    }
  }

  Future<bool> isAvailable() async => await version() != null;

  /// Resolves [url] to metadata + the best audio stream URL.
  Future<YtDlpInfo> resolve(String url,
      {String format = 'ba/bestaudio'}) async {
    ProcessResult result;
    try {
      result =
          await Process.run(executable, ytDlpResolveArgs(url, format: format))
              .timeout(const Duration(seconds: 60));
    } on ProcessException {
      throw const YtDlpException(YtDlpError.missing);
    } catch (_) {
      throw const YtDlpException(YtDlpError.failed);
    }
    if (result.exitCode != 0) {
      throw const YtDlpException(YtDlpError.failed);
    }
    try {
      final json = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      final stream = json['url'] as String?;
      if (stream == null || stream.isEmpty) {
        throw const YtDlpException(YtDlpError.failed);
      }
      final headers = <String, String>{};
      final rawHeaders = json['http_headers'];
      if (rawHeaders is Map) {
        rawHeaders.forEach((k, v) {
          if (k is String && v is String) headers[k] = v;
        });
      }
      final seconds = (json['duration'] as num?)?.toInt();
      return YtDlpInfo(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'YouTube',
        channel:
            json['uploader'] as String? ?? json['channel'] as String? ?? '',
        duration: seconds == null ? null : Duration(seconds: seconds),
        thumbnailUrl: json['thumbnail'] as String? ?? '',
        streamUrl: Uri.parse(stream),
        httpHeaders: headers,
      );
    } on YtDlpException {
      rethrow;
    } catch (_) {
      throw const YtDlpException(YtDlpError.failed);
    }
  }

  /// Downloads the audio of [url] into [directory], reporting
  /// 0..1 progress. Returns the final file path.
  Future<String> download(
    String url,
    String directory, {
    required bool mp3,
    required YtDlpDownload handle,
    void Function(double progress)? onProgress,
  }) async {
    await Directory(directory).create(recursive: true);
    Process process;
    try {
      final args = ytDlpDownloadArgs(url, directory, mp3: mp3);
      final ffmpeg = _ffmpegLocation;
      if (ffmpeg != null) args.insertAll(0, ['--ffmpeg-location', ffmpeg]);
      process = await Process.start(executable, args);
    } on ProcessException {
      throw const YtDlpException(YtDlpError.missing);
    }
    handle._process = process;
    if (handle.cancelled) process.kill(ProcessSignal.sigterm);

    String? finalPath;
    final stderrBuffer = StringBuffer();
    final stdoutDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final progress = parseYtDlpProgress(line);
      if (progress != null) {
        onProgress?.call(progress);
      } else if (line.trim().isNotEmpty &&
          !line.startsWith('[') &&
          (line.contains('/') || line.contains('\\'))) {
        // --print after_move:filepath
        finalPath = line.trim();
      }
    }).asFuture<void>();
    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .listen(stderrBuffer.write)
        .asFuture<void>();
    final exitCode = await process.exitCode.timeout(const Duration(minutes: 30),
        onTimeout: () {
      process.kill(ProcessSignal.sigkill);
      return -1;
    });
    await Future.wait([stdoutDone, stderrDone]);
    if (handle.cancelled) {
      throw const YtDlpException(YtDlpError.cancelled);
    }
    if (exitCode != 0 || finalPath == null) {
      throw const YtDlpException(YtDlpError.failed);
    }
    onProgress?.call(1);
    return finalPath!;
  }
}
