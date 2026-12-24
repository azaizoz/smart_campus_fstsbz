import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/pomodoro/music_logic.dart';

MusicTrack track(String name, int added, {int? id}) => MusicTrack(
      path: id == null ? '/music/$name.mp3' : 'content://media/$id',
      name: name,
      dateAddedSeconds: added,
      source: id == null ? 'picked' : 'phone',
      mediaId: id,
    );

void main() {
  final a = track('Zebra', 100, id: 1);
  final b = track('alpha', 300, id: 2);
  final c = track('Mango', 200);

  test('newest first: من الجديد للقديم', () {
    final sorted = sortMusicTracks([a, b, c], MusicSortMode.newest, const []);
    expect(sorted.map((t) => t.name), ['alpha', 'Mango', 'Zebra']);
  });

  test('A-Z ignores case', () {
    final sorted = sortMusicTracks([a, b, c], MusicSortMode.az, const []);
    expect(sorted.map((t) => t.name), ['alpha', 'Mango', 'Zebra']);
  });

  test('manual order survives, unknown songs go last newest first', () {
    final manual = [c.key, a.key];
    final sorted = sortMusicTracks([a, b, c], MusicSortMode.manual, manual);
    expect(sorted.map((t) => t.name), ['Mango', 'Zebra', 'alpha']);
    // Switching away and back keeps the same manual order.
    sortMusicTracks([a, b, c], MusicSortMode.az, manual);
    final back = sortMusicTracks([a, b, c], MusicSortMode.manual, manual);
    expect(back.map((t) => t.name), ['Mango', 'Zebra', 'alpha']);
  });

  test('YouTube ids from links and bare ids', () {
    expect(parseYouTubeVideoId('jfKfPfyJRdk'), 'jfKfPfyJRdk');
    expect(
        parseYouTubeVideoId('https://www.youtube.com/watch?v=jfKfPfyJRdk&t=9'),
        'jfKfPfyJRdk');
    expect(parseYouTubeVideoId('https://youtu.be/jfKfPfyJRdk?si=x'),
        'jfKfPfyJRdk');
    expect(parseYouTubeVideoId('https://www.youtube.com/shorts/jfKfPfyJRdk'),
        'jfKfPfyJRdk');
    expect(parseYouTubeVideoId('lofi piano'), isNull);
    expect(
        parseYouTubeVideoId('https://example.com/watch?v=jfKfPfyJRdk'), isNull);
  });

  group('Android/ folder exclusion', () {
    test('paths under Android/ are excluded, music folders pass', () {
      expect(isExcludedAudioPath('Android/media/com.whatsapp/'), isTrue);
      expect(isExcludedAudioPath('Android/data/com.app/files/'), isTrue);
      expect(
          isExcludedAudioPath('/storage/emulated/0/Android/media/x/'), isTrue);
      expect(isExcludedAudioPath('Music/'), isFalse);
      expect(isExcludedAudioPath('Download/'), isFalse);
      expect(isExcludedAudioPath(''), isFalse);
      expect(isExcludedAudioPath(null), isFalse);
      // A folder merely containing the word is not the Android folder.
      expect(isExcludedAudioPath('Music/Android Mix/'), isFalse);
    });

    test('600 phone songs: app audios dropped, real music kept', () {
      MusicTrack phone(int i, String folder) => MusicTrack(
            path: 'content://media/$i',
            name: 'song$i',
            source: 'phone',
            mediaId: i,
            relativePath: folder,
          );
      final all = [
        for (var i = 0; i < 480; i++)
          phone(i, i.isEven ? 'Music/' : 'Download/'),
        for (var i = 480; i < 600; i++)
          phone(i, 'Android/media/com.whatsapp/WhatsApp Audio/'),
      ];
      final kept = excludeSystemAudioTracks(all);
      expect(all.length, 600);
      expect(kept.length, 480);
      expect(kept.any((t) => t.relativePath.contains('Android')), isFalse);
    });

    test('picked files are never excluded', () {
      const picked = MusicTrack(
          path: '/app/Android/song.mp3',
          name: 'song',
          source: 'picked',
          relativePath: 'Android/');
      expect(excludeSystemAudioTracks([picked]).length, 1);
    });
  });

  group('YtVideo list (editable YouTube list)', () {
    test('seed defaults round-trip through encode/decode', () {
      final decoded = decodeYtVideos(encodeYtVideos(defaultYtVideos));
      expect(decoded!.map((v) => v.id), defaultYtVideos.map((v) => v.id));
      expect(decoded.first.titleFr, 'Mix lofi calme');
    });

    test('nothing saved seeds defaults, saved empty stays empty', () {
      expect(decodeYtVideos(null), isNull);
      expect(decodeYtVideos('not json'), isNull);
      expect(decodeYtVideos('[]'), isEmpty);
    });

    test('add appends and rejects duplicates', () {
      const v = YtVideo(id: 'abc12345678', titleAr: 'جديد', titleFr: 'Nouveau');
      final added = addYtVideo(defaultYtVideos, v);
      expect(added!.last.id, 'abc12345678');
      expect(addYtVideo(added, v), isNull);
      expect(addYtVideo(defaultYtVideos, defaultYtVideos.first), isNull);
    });

    test('remove and edit title/channel', () {
      final removed = removeYtVideo(defaultYtVideos, defaultYtVideos.first.id);
      expect(removed.length, defaultYtVideos.length - 1);
      final edited = editYtVideo(
          defaultYtVideos, defaultYtVideos.first.id, 'عنواني', 'قناتي');
      expect(edited.first.titleAr, 'عنواني');
      expect(edited.first.titleFr, 'عنواني');
      expect(edited.first.channel, 'قناتي');
      // Edit survives persistence.
      final back = decodeYtVideos(encodeYtVideos(edited))!;
      expect(back.first.titleAr, 'عنواني');
    });

    test('reorder moves down and up, persisted', () {
      final down = reorderYtVideos(defaultYtVideos, 0, 2);
      expect(down[2].id, defaultYtVideos[0].id);
      final up = reorderYtVideos(down, 2, 0);
      expect(up.map((v) => v.id), defaultYtVideos.map((v) => v.id));
      final back = decodeYtVideos(encodeYtVideos(down))!;
      expect(back.map((v) => v.id), down.map((v) => v.id));
    });

    test('filter searches titles, channel and tags', () {
      expect(filterYtVideos(defaultYtVideos, 'lofi').length, 1);
      expect(filterYtVideos(defaultYtVideos, 'مطر').length, 2);
      expect(filterYtVideos(defaultYtVideos, ''), defaultYtVideos);
      expect(filterYtVideos(defaultYtVideos, 'zzz'), isEmpty);
    });

    test('oEmbed builds entry, manual title wins, fallback works', () {
      final fromApi = ytVideoFromOEmbed('abc12345678', {
        'title': 'Real title',
        'author_name': 'Some channel',
        'thumbnail_url': 'https://i.ytimg.com/vi/abc12345678/hq.jpg',
      });
      expect(fromApi.titleFr, 'Real title');
      expect(fromApi.channel, 'Some channel');
      expect(fromApi.thumbnail, contains('hq.jpg'));
      final manual = ytVideoFromOEmbed('abc12345678', {'title': 'Real title'},
          manualTitle: 'عنواني أنا');
      expect(manual.titleAr, 'عنواني أنا');
      final fallback = ytVideoFromOEmbed('abc12345678', null);
      expect(fallback.titleFr, 'YouTube');
      expect(fallback.thumbnail,
          'https://i.ytimg.com/vi/abc12345678/hqdefault.jpg');
    });

    test('account sync: server wins, dirty local wins, first sync uploads',
        () {
      expect(decideYtSync(serverExists: true, dirty: false),
          YtSyncAction.useServer);
      expect(decideYtSync(serverExists: true, dirty: true),
          YtSyncAction.uploadLocal);
      expect(decideYtSync(serverExists: false, dirty: false),
          YtSyncAction.uploadLocal);
      expect(decideYtSync(serverExists: false, dirty: true),
          YtSyncAction.uploadLocal);
    });

    test('merge: deletion stays deleted, server additions kept', () {
      YtVideo v(String id) =>
          YtVideo(id: id, titleAr: id, titleFr: id, channel: '', tag: '');
      // Regression: user deletes 'b' locally; server still has it.
      // Plain union resurrected it — three-way merge must not.
      expect(
          mergeYtVideos([v('a'), v('b')], [v('a')], baseIds: {'a', 'b'})
              .map((e) => e.id),
          ['a']);
      // Delete everything: stays empty, not refilled from server.
      expect(
          mergeYtVideos([v('a'), v('b')], const [], baseIds: {'a', 'b'}),
          isEmpty);
      // Server addition from another device (not in base) is kept,
      // local addition kept, local order wins.
      expect(
          mergeYtVideos([v('a'), v('b'), v('s')], [v('b'), v('c')],
                  baseIds: {'a', 'b'})
              .map((e) => e.id),
          ['b', 'c', 's']);
      // Legacy install without base: local wins, deletion sticks.
      expect(mergeYtVideos([v('a'), v('b')], [v('a')]).map((e) => e.id),
          ['a']);
    });

    test('phone cache round-trip, system audio dropped', () {
      const tracks = [
        MusicTrack(path: 'content://1', name: 'A', source: 'phone', mediaId: 1, relativePath: 'Music/'),
        MusicTrack(path: 'content://2', name: 'B', source: 'phone', mediaId: 2, relativePath: 'Android/media/'),
        MusicTrack(path: '/x.mp3', name: 'C'),
      ];
      final back = decodePhoneTrackCache(encodePhoneTrackCache(tracks));
      expect(back.map((t) => t.name), ['A']);
      expect(decodePhoneTrackCache(null), isEmpty);
      expect(decodePhoneTrackCache('broken'), isEmpty);
    });

    test('music scroll offset sanitized', () {
      expect(sanitizeMusicScrollOffset(null), 0);
      expect(sanitizeMusicScrollOffset(-5), 0);
      expect(sanitizeMusicScrollOffset(double.nan), 0);
      expect(sanitizeMusicScrollOffset(123.5), 123.5);
    });

    test('server payload parsing: missing list vs empty list', () {
      expect(parseServerYtVideos({'exists': false, 'videos': []}), isNull);
      expect(parseServerYtVideos({'exists': false, 'videos': null}), isNull);
      expect(parseServerYtVideos({'exists': true, 'videos': []}), isEmpty);
      final parsed = parseServerYtVideos({
        'exists': true,
        'videos': [
          {'id': 'abc12345678', 'titleFr': 'T', 'channel': 'C'},
          {'id': '', 'titleFr': 'bad'},
        ],
      })!;
      expect(parsed.length, 1);
      expect(parsed.first.titleFr, 'T');
    });
  });
}
