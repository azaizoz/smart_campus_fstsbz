import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/pomodoro/music_logic.dart';
import 'package:mon_campus/features/pomodoro/youtube_audio.dart';

void main() {
  group('parseYoutubeDurationLabel', () {
    test('parses h:mm:ss and m:ss', () {
      expect(parseYoutubeDurationLabel('1:01:14'),
          const Duration(hours: 1, minutes: 1, seconds: 14));
      expect(parseYoutubeDurationLabel('3:45'),
          const Duration(minutes: 3, seconds: 45));
    });

    test('rejects empty and garbage (live streams have no label)', () {
      expect(parseYoutubeDurationLabel(null), isNull);
      expect(parseYoutubeDurationLabel(''), isNull);
      expect(parseYoutubeDurationLabel('LIVE'), isNull);
      expect(parseYoutubeDurationLabel('1:2:3:4'), isNull);
    });
  });

  group('parseYoutubeSearchHtml', () {
    String page(List<Map<String, dynamic>> renderers) {
      final data = {
        'contents': [
          for (final r in renderers) {'videoRenderer': r},
        ],
      };
      return '<html><script>var ytInitialData = ${jsonEncode(data)};</script></html>';
    }

    Map<String, dynamic> renderer(String id, String title, String? length) => {
          'videoId': id,
          'title': {
            'runs': [
              {'text': title}
            ]
          },
          'ownerText': {
            'runs': [
              {'text': 'Lofi Girl'}
            ]
          },
          if (length != null) 'lengthText': {'simpleText': length},
        };

    test('extracts videos with title, channel and duration', () {
      final results = parseYoutubeSearchHtml(page([
        renderer('lTRiuFIWV54', '1 A.M Study Session', '1:01:14'),
        renderer('dQw4w9WgXcQ', 'Never Gonna Give You Up', '3:33'),
      ]));
      expect(results.length, 2);
      expect(results.first.id, 'lTRiuFIWV54');
      expect(results.first.channel, 'Lofi Girl');
      expect(results.first.duration,
          const Duration(hours: 1, minutes: 1, seconds: 14));
      expect(results.first.thumbnail, contains('lTRiuFIWV54'));
    });

    test('skips live streams (no duration) and duplicates', () {
      final results = parseYoutubeSearchHtml(page([
        renderer('jfKfPfyJRdk', 'lofi radio live', null),
        renderer('dQw4w9WgXcQ', 'Song', '3:33'),
        renderer('dQw4w9WgXcQ', 'Song again', '3:33'),
      ]));
      expect(results.map((r) => r.id), ['dQw4w9WgXcQ']);
    });

    test('returns empty on unexpected page', () {
      expect(parseYoutubeSearchHtml('<html>nope</html>'), isEmpty);
    });
  });

  group('YouTube queue tracks', () {
    test('ytVideoToTrack carries id, channel and thumbnail', () {
      final track = ytVideoToTrack(
        const YtVideo(
            id: 'dQw4w9WgXcQ',
            titleAr: 'أغنية',
            titleFr: 'Chanson',
            channel: 'Rick Astley'),
        isAr: false,
      );
      expect(track.isYoutube, isTrue);
      expect(track.key, 'youtube:dQw4w9WgXcQ');
      expect(track.name, 'Chanson');
      expect(track.artist, 'Rick Astley');
      expect(track.artworkUrl, contains('dQw4w9WgXcQ'));
    });

    test('search result converts to track and list entry', () {
      const result = YoutubeSearchResult(
        id: 'dQw4w9WgXcQ',
        title: 'Song',
        channel: 'Channel',
        duration: Duration(minutes: 3, seconds: 33),
      );
      expect(result.toTrack().durationMs, 213000);
      expect(result.toYtVideo().id, 'dQw4w9WgXcQ');
    });
  });

  group('nextQueueIndex / previousQueueIndex', () {
    int firstRandom(int max) => 0;

    test('advances and wraps on manual next', () {
      expect(
          nextQueueIndex(
              length: 3,
              current: 0,
              auto: false,
              repeatMode: MusicRepeatMode.off,
              shuffle: false,
              randomBelow: firstRandom),
          1);
      expect(
          nextQueueIndex(
              length: 3,
              current: 2,
              auto: false,
              repeatMode: MusicRepeatMode.off,
              shuffle: false,
              randomBelow: firstRandom),
          0);
    });

    test('auto-advance stops at end unless repeat-all', () {
      expect(
          nextQueueIndex(
              length: 3,
              current: 2,
              auto: true,
              repeatMode: MusicRepeatMode.off,
              shuffle: false,
              randomBelow: firstRandom),
          isNull);
      expect(
          nextQueueIndex(
              length: 3,
              current: 2,
              auto: true,
              repeatMode: MusicRepeatMode.all,
              shuffle: false,
              randomBelow: firstRandom),
          0);
    });

    test('repeat-one restarts on auto-advance only', () {
      expect(
          nextQueueIndex(
              length: 3,
              current: 1,
              auto: true,
              repeatMode: MusicRepeatMode.one,
              shuffle: false,
              randomBelow: firstRandom),
          1);
    });

    test('shuffle never repeats current; previous wraps', () {
      expect(
          nextQueueIndex(
              length: 3,
              current: 0,
              auto: false,
              repeatMode: MusicRepeatMode.off,
              shuffle: true,
              randomBelow: (max) => 0 == 0 ? 1 : 0),
          isNot(0));
      expect(
          previousQueueIndex(
              length: 3, current: 0, shuffle: false, randomBelow: firstRandom),
          2);
      expect(
          nextQueueIndex(
              length: 0,
              current: null,
              auto: false,
              repeatMode: MusicRepeatMode.off,
              shuffle: false,
              randomBelow: firstRandom),
          isNull);
    });
  });

  test('error messages are friendly in both languages', () {
    for (final kind in YoutubeAudioError.values) {
      for (final isAr in [true, false]) {
        final message = youtubeAudioErrorMessage(kind, isAr: isAr);
        expect(message, isNotEmpty);
        expect(message, isNot(contains('Exception')));
      }
    }
  });

  group('innertube/piped/invidious parsers', () {
    test('parseInnertubePlayer picks best audio format', () {
      final parsed = parseInnertubePlayer({
        'playabilityStatus': {'status': 'OK'},
        'videoDetails': {
          'title': 'Lofi',
          'author': 'Lofi Girl',
          'lengthSeconds': '14701',
          'isLiveContent': false,
        },
        'streamingData': {
          'adaptiveFormats': [
            {
              'mimeType': 'audio/webm',
              'bitrate': 70000,
              'url': 'https://x/low'
            },
            {
              'mimeType': 'video/mp4',
              'bitrate': 900000,
              'url': 'https://x/vid'
            },
            {
              'mimeType': 'audio/webm',
              'bitrate': 160000,
              'url': 'https://x/high'
            },
            {'mimeType': 'audio/mp4', 'bitrate': 999000},
          ],
        },
      });
      expect(parsed, isNotNull);
      expect(parsed!.url.toString(), 'https://x/high');
      // All audio formats are kept as load candidates, best first:
      // one googlevideo host can 503 while another format works.
      expect(parsed.urls.map((u) => u.toString()),
          ['https://x/high', 'https://x/low']);
      expect(parsed.duration, const Duration(seconds: 14701));
      expect(parsed.isLive, isFalse);
    });

    test('parsePipedAudio and parseInvidiousAudio pick best', () {
      expect(
          parsePipedAudio({
            'audioStreams': [
              {'url': 'https://x/a', 'bitrate': 64000},
              {'url': 'https://x/b', 'bitrate': 128000},
            ],
          }).toString(),
          'https://x/b');
      expect(
          parseInvidiousAudio({
            'adaptiveFormats': [
              {'type': 'audio/webm', 'url': 'https://x/a', 'bitrate': '64000'},
              {'type': 'audio/webm', 'url': 'https://x/b', 'bitrate': '160000'},
              {'type': 'video/mp4', 'url': 'https://x/v', 'bitrate': '999000'},
            ],
          }).toString(),
          'https://x/b');
      expect(parsePipedAudio({'error': 'blocked'}), isNull);
      expect(parseInvidiousAudio({'error': 'denied'}), isNull);
    });

    test('client rotation clamps attempts to known clients', () {
      expect(YoutubeAudioService.clientIndexForAttempt(0), 0);
      expect(YoutubeAudioService.clientIndexForAttempt(1), 1);
      expect(YoutubeAudioService.clientIndexForAttempt(2), 2);
      expect(YoutubeAudioService.clientIndexForAttempt(9),
          YoutubeAudioService.innertubeClients.length - 1);
      expect(YoutubeAudioService.innertubeClients.map((c) => c.name),
          ['VISIONOS', 'ANDROID_VR', 'IOS']);
    });

    test('resolved audio falls back to streamUrl without candidates', () {
      final resolved = YoutubeResolvedAudio(
        videoId: 'dQw4w9WgXcQ',
        title: 't',
        channel: 'c',
        duration: null,
        thumbnailUrl: '',
        streamUrl: Uri.parse('https://x/only'),
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      expect(resolved.urls.map((u) => u.toString()), ['https://x/only']);
    });

    test('seed list has no live or known-dead entries', () {
      final ids = defaultYtVideos.map((v) => v.id).toSet();
      expect(ids.intersection(knownLiveYtIds), isEmpty);
      expect(ids.contains('JJtro_TNAdY'), isFalse);
      expect(ids.contains('PONuvGFTfK0'), isFalse);
      expect(ids.contains('8b3fqIBrNW0'), isTrue);
    });
  });
}
