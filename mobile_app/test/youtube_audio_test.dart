import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  group('rejected vs stalled diagnostics', () {
    test('googlevideo HTTP refusal is rejected, no-progress is stalled', () {
      expect(
          classifyYoutubeFailure(Exception('PlayerException: Source error, '
              'InvalidResponseCodeException: Response code: 403')),
          YoutubeFailureKind.rejected);
      expect(classifyYoutubeFailure(Exception('Response code: 503')),
          YoutubeFailureKind.rejected);
      expect(classifyYoutubeFailure(TimeoutException('youtube no progress')),
          YoutubeFailureKind.stalled);
      expect(
          classifyYoutubeFailure(
              const YoutubeAudioException(YoutubeAudioError.streamStalled)),
          YoutubeFailureKind.stalled);
      expect(classifyYoutubeFailure(Exception('something else')),
          YoutubeFailureKind.other);
      expect(classifyYoutubeFailure(Exception('(0) Source error')),
          YoutubeFailureKind.other);
      expect(classifyYoutubeFailure(null), YoutubeFailureKind.other);
    });

    test('log codes and friendly messages stay distinct', () {
      expect(youtubeAudioErrorLogCode(YoutubeAudioError.streamRejected),
          'YT_STREAM_REJECTED');
      expect(youtubeAudioErrorLogCode(YoutubeAudioError.streamStalled),
          'YT_STREAM_STALLED');
      for (final isAr in [true, false]) {
        final rejected = youtubeAudioErrorMessage(
            YoutubeAudioError.streamRejected,
            isAr: isAr);
        final stalled = youtubeAudioErrorMessage(
            YoutubeAudioError.streamStalled,
            isAr: isAr);
        expect(rejected, isNot(stalled));
        expect(rejected, isNot(contains('403')));
        expect(stalled, isNot(contains('Exception')));
      }
    });
  });

  group('itag 140 download fallback selection', () {
    YoutubeStreamCandidate cand(int itag, String mime, int bitrate) =>
        YoutubeStreamCandidate(
          url: Uri.parse('https://googlevideo.example/v?itag=$itag'),
          itag: itag,
          mimeType: mime,
          bitrate: bitrate,
        );

    test('picks itag 140 over higher-bitrate webm', () {
      final picked = pickYoutubeM4aCandidate([
        cand(251, 'audio/webm', 160000),
        cand(140, 'audio/mp4', 128000),
        cand(139, 'audio/mp4', 48000),
      ]);
      expect(picked?.effectiveItag, 140);
    });

    test('falls back to other M4A, never to webm-only', () {
      expect(
          pickYoutubeM4aCandidate([cand(251, 'audio/webm', 160000)]), isNull);
      expect(
          pickYoutubeM4aCandidate([
            cand(251, 'audio/webm', 160000),
            cand(139, 'audio/mp4', 48000),
          ])?.effectiveItag,
          139);
    });

    test('bare googlevideo URL carries itag/mime in its query', () {
      final candidate = YoutubeStreamCandidate.fromUrl(Uri.parse(
          'https://rr.example/videoplayback?itag=140&mime=audio%2Fmp4'));
      expect(candidate.isItag140, isTrue);
      expect(candidate.isM4a, isTrue);
    });

    test('only short tracks are eligible', () {
      expect(
          youtubeDownloadFallbackEligible(const Duration(minutes: 3)), isTrue);
      expect(
          youtubeDownloadFallbackEligible(const Duration(minutes: 20)), isTrue);
      expect(
          youtubeDownloadFallbackEligible(
              const Duration(minutes: 20, seconds: 1)),
          isFalse);
      expect(
          youtubeDownloadFallbackEligible(const Duration(hours: 4)), isFalse);
      expect(youtubeDownloadFallbackEligible(null), isFalse);
      expect(youtubeDownloadFallbackEligible(Duration.zero), isFalse);
    });

    test('innertube candidates keep itag/mime for the download pick', () {
      final parsed = parseInnertubePlayer({
        'playabilityStatus': {'status': 'OK'},
        'videoDetails': {
          'title': 'Snowman',
          'author': 'Sia',
          'lengthSeconds': '200',
          'isLiveContent': false,
        },
        'streamingData': {
          'adaptiveFormats': [
            {
              'itag': 251,
              'mimeType': 'audio/webm; codecs="opus"',
              'bitrate': 160000,
              'url': 'https://x/webm',
            },
            {
              'itag': 140,
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 128000,
              'url': 'https://x/m4a',
            },
          ],
        },
      });
      expect(parsed, isNotNull);
      expect(parsed!.candidates.map((c) => c.effectiveItag), [140, 251]);
      expect(pickYoutubeM4aCandidate(parsed.candidates)?.url.toString(),
          'https://x/m4a');
    });

    test('piped/invidious prefer itag 140 over bitrate', () {
      final piped = parsePipedCandidate({
        'audioStreams': [
          {'url': 'https://x/webm', 'bitrate': 160000, 'format': 'WEBM'},
          {'url': 'https://x/m4a', 'bitrate': 128000, 'format': 'M4A'},
        ],
      });
      expect(piped?.url.toString(), 'https://x/m4a');
      final invidious = parseInvidiousCandidate({
        'adaptiveFormats': [
          {
            'url': 'https://x/webm',
            'type': 'audio/webm',
            'bitrate': '160000',
            'itag': '251',
          },
          {
            'url': 'https://x/m4a',
            'type': 'audio/mp4',
            'bitrate': '128000',
            'itag': '140',
          },
        ],
      });
      expect(invidious?.effectiveItag, 140);
    });
  });

  group('offline download file handling', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mc_yt_test');
    });
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    final candidate = YoutubeStreamCandidate(
      url: Uri.parse('https://googlevideo.example/v?itag=140'),
      itag: 140,
      mimeType: 'audio/mp4',
    );

    test('successful download renames .part to .m4a, no .part left', () async {
      final bytes = List<int>.filled(50000, 7);
      final client = MockClient((request) async => http.Response.bytes(
            bytes,
            200,
            headers: {'content-type': 'audio/mp4'},
          ));
      final destination = File('${dir.path}/UWCwaMY6Uo4.m4a');
      final progress = <double>[];
      final file = await downloadYoutubeM4a(
        candidate: candidate,
        destination: destination,
        client: client,
        onProgress: progress.add,
      );
      expect(file.path, destination.path);
      expect(await file.length(), bytes.length);
      expect(await File('${destination.path}.part').exists(), isFalse);
      expect(progress.last, 1);
    });

    test('403 is rejected, .part removed, previous copy untouched', () async {
      final destination = File('${dir.path}/UWCwaMY6Uo4.m4a');
      await destination.writeAsBytes(List<int>.filled(40000, 3));
      final client =
          MockClient((request) async => http.Response('Forbidden', 403));
      await expectLater(
        downloadYoutubeM4a(
            candidate: candidate, destination: destination, client: client),
        throwsA(isA<YoutubeAudioException>()
            .having((e) => e.kind, 'kind', YoutubeAudioError.streamRejected)),
      );
      expect(await File('${destination.path}.part').exists(), isFalse);
      expect(await destination.length(), 40000);
    });

    test('error page with 200 is rejected, not saved as audio', () async {
      final client = MockClient((request) async => http.Response(
            '<html>consent</html>' * 4000,
            200,
            headers: {'content-type': 'text/html'},
          ));
      final destination = File('${dir.path}/UWCwaMY6Uo4.m4a');
      await expectLater(
        downloadYoutubeM4a(
            candidate: candidate, destination: destination, client: client),
        throwsA(isA<YoutubeAudioException>()
            .having((e) => e.kind, 'kind', YoutubeAudioError.streamRejected)),
      );
      expect(await destination.exists(), isFalse);
      expect(await File('${destination.path}.part').exists(), isFalse);
    });

    test('truncated body is stalled, not a playable file', () async {
      final part = File('${dir.path}/x.m4a.part');
      await expectLater(
        writeYoutubeDownloadPart(
          Stream.fromIterable([List<int>.filled(40000, 1)]),
          part,
          expectedBytes: 90000,
        ),
        throwsA(isA<YoutubeAudioException>()
            .having((e) => e.kind, 'kind', YoutubeAudioError.streamStalled)),
      );
    });

    test('bytes stopping is stalled (idle timeout)', () async {
      final part = File('${dir.path}/x.m4a.part');
      final controller = StreamController<List<int>>();
      final future = writeYoutubeDownloadPart(
        controller.stream,
        part,
        idleTimeout: const Duration(milliseconds: 100),
      );
      controller.add(List<int>.filled(40000, 1));
      await expectLater(
        future,
        throwsA(isA<YoutubeAudioException>()
            .having((e) => e.kind, 'kind', YoutubeAudioError.streamStalled)),
      );
      await controller.close();
    });

    test('chunked download reassembles range chunks in order', () async {
      final bytes = List<int>.generate(2600000, (i) => i % 251);
      final ranges = <String>[];
      final client = MockClient((request) async {
        final range = request.url.queryParameters['range'];
        ranges.add(range ?? 'none');
        if (range == null) {
          return http.Response.bytes(bytes, 200,
              headers: {'content-type': 'audio/mp4'});
        }
        final parts = range.split('-');
        final start = int.parse(parts[0]);
        final end = int.parse(parts[1]);
        return http.Response.bytes(bytes.sublist(start, end + 1), 200,
            headers: {'content-type': 'audio/mp4'});
      });
      final chunkedCandidate = YoutubeStreamCandidate(
        url: Uri.parse(
            'https://googlevideo.example/v?itag=140&clen=${bytes.length}'),
        itag: 140,
        mimeType: 'audio/mp4',
      );
      final destination = File('${dir.path}/UWCwaMY6Uo4.m4a');
      final progress = <double>[];
      final file = await downloadYoutubeM4a(
        candidate: chunkedCandidate,
        destination: destination,
        client: client,
        onProgress: progress.add,
      );
      expect(await file.readAsBytes(), bytes);
      expect(ranges, ['0-1048575', '1048576-2097151', '2097152-2599999']);
      expect(progress.last, 1);
      expect(await File('${destination.path}.part').exists(), isFalse);
    });

    test('chunk refusal falls back to one plain full GET', () async {
      final bytes = List<int>.filled(2600000, 9);
      final codes = <String>[];
      final client = MockClient((request) async {
        if (request.url.queryParameters.containsKey('range')) {
          return http.Response('Forbidden', 403);
        }
        return http.Response.bytes(bytes, 200,
            headers: {'content-type': 'audio/mp4'});
      });
      final chunkedCandidate = YoutubeStreamCandidate(
        url: Uri.parse(
            'https://googlevideo.example/v?itag=140&clen=${bytes.length}'),
        itag: 140,
        mimeType: 'audio/mp4',
      );
      final destination = File('${dir.path}/UWCwaMY6Uo4.m4a');
      final file = await downloadYoutubeM4a(
        candidate: chunkedCandidate,
        destination: destination,
        client: client,
        onDiagnostic: codes.add,
      );
      expect(await file.length(), bytes.length);
      expect(codes, ['YT_DOWNLOAD_CHUNK_FALLBACK']);
    });

    test('offline naming + sidecar metadata round-trip', () {
      expect(youtubeOfflineFileName('UWCwaMY6Uo4'), 'UWCwaMY6Uo4.m4a');
      expect(youtubeOfflineSidecarName('UWCwaMY6Uo4'), 'UWCwaMY6Uo4.json');
      const meta = YoutubeOfflineMetadata(
        videoId: 'UWCwaMY6Uo4',
        title: 'Snowman',
        channel: 'Sia',
        durationMs: 200000,
        artworkUrl: 'https://i.ytimg.com/vi/UWCwaMY6Uo4/hqdefault.jpg',
        downloadedAtSeconds: 123,
      );
      final back = YoutubeOfflineMetadata.fromJson(
          jsonDecode(jsonEncode(meta.toJson())));
      expect(back?.title, 'Snowman');
      expect(back?.channel, 'Sia');
      expect(back?.durationMs, 200000);
      expect(YoutubeOfflineMetadata.fromJson({'videoId': 'nope'}), isNull);
      expect(YoutubeOfflineMetadata.fromJson(null), isNull);
    });
  });
}
