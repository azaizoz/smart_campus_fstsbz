import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/pomodoro/yt_dlp_service.dart';

void main() {
  group('parseYtDlpProgress', () {
    test('parses download percentage', () {
      expect(
          parseYtDlpProgress(
              '[download]  42.3% of  3.21MiB at  1.20MiB/s ETA 00:02'),
          closeTo(0.423, 0.001));
      expect(parseYtDlpProgress('[download] 100% of 3.21MiB'), 1);
      expect(parseYtDlpProgress('[download]   0.0% of ~3MiB'), 0);
    });

    test('ignores other lines', () {
      expect(parseYtDlpProgress('[ExtractAudio] Destination: x.m4a'), isNull);
      expect(parseYtDlpProgress('/home/x/Musique/song [abc].m4a'), isNull);
      expect(parseYtDlpProgress(''), isNull);
    });
  });

  group('yt-dlp arguments', () {
    test('resolve asks best audio JSON, no playlist', () {
      final args = ytDlpResolveArgs('https://youtu.be/8b3fqIBrNW0');
      expect(args, contains('--no-playlist'));
      expect(args, contains('ba/bestaudio'));
      expect(args, contains('-j'));
      expect(args.last, 'https://youtu.be/8b3fqIBrNW0');
    });

    test('download M4A by default, MP3 on request', () {
      final m4a = ytDlpDownloadArgs('u', '/tmp/mus', mp3: false);
      expect(m4a[m4a.indexOf('--audio-format') + 1], 'm4a');
      expect(m4a, contains('--newline'));
      expect(m4a.any((a) => a.startsWith('/tmp/mus/')), isTrue);
      final mp3 = ytDlpDownloadArgs('u', '/tmp/mus', mp3: true);
      expect(mp3[mp3.indexOf('--audio-format') + 1], 'mp3');
    });
  });

  test('streaming rotates m4a/webm fresh resolves', () {
    expect(ytDlpStreamFormats.length, greaterThanOrEqualTo(3));
    expect(ytDlpStreamFormats.first, contains('m4a'));
    expect(ytDlpStreamFormats[1], 'ba/bestaudio');
    final args = ytDlpResolveArgs('u', format: ytDlpStreamFormats.first);
    expect(args[args.indexOf('-f') + 1], ytDlpStreamFormats.first);
    expect(YtDlpService.cacheDirectory(), endsWith('/yt-cache'));
  });

  test('download directory is Documents/MonCampus/Musique', () {
    expect(YtDlpService.downloadDirectory(),
        endsWith('/Documents/MonCampus/Musique'));
  });
}
