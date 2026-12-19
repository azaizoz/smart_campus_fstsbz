import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/pomodoro/music_audio_handler.dart';
import 'package:mon_campus/features/pomodoro/music_logic.dart';

void main() {
  group('mediaItemForTrack', () {
    test('carries title, artist, album, duration and artwork', () {
      const track = MusicTrack(
        path: 'content://media/external/audio/media/42',
        name: 'Lofi Focus',
        artist: 'Someone',
        album: 'Study',
        durationMs: 187000,
        source: 'phone',
        mediaId: 42,
      );
      final item = mediaItemForTrack(
        track,
        artUri: Uri.parse('file:///tmp/art.jpg'),
      );
      expect(item.id, 'phone:42');
      expect(item.title, 'Lofi Focus');
      expect(item.artist, 'Someone');
      expect(item.album, 'Study');
      expect(item.duration, const Duration(milliseconds: 187000));
      expect(item.artUri.toString(), 'file:///tmp/art.jpg');
    });

    test('player duration wins, empty tags fall back honestly', () {
      const track = MusicTrack(path: '/tmp/a.mp3', name: 'a');
      final item = mediaItemForTrack(
        track,
        duration: const Duration(seconds: 95),
      );
      expect(item.artist, 'Mon Campus');
      expect(item.album, isNull);
      expect(item.duration, const Duration(seconds: 95));
    });

    test('unknown duration stays null so no fake seek bar', () {
      const track = MusicTrack(path: '/tmp/a.mp3', name: 'a');
      expect(mediaItemForTrack(track).duration, isNull);
    });
  });

  group('repeat / shuffle mapping', () {
    test('repeat modes round-trip', () {
      for (final mode in MusicRepeatMode.values) {
        expect(musicRepeatMode(audioServiceRepeatMode(mode)), mode);
      }
    });
  });

  group('musicMediaControls', () {
    test('playing shows pause between previous and next', () {
      final controls = musicMediaControls(playing: true);
      expect(controls.map((c) => c.action), [
        MediaAction.skipToPrevious,
        MediaAction.pause,
        MediaAction.stop,
        MediaAction.skipToNext,
      ]);
    });

    test('paused shows play', () {
      final controls = musicMediaControls(playing: false);
      expect(controls[1].action, MediaAction.play);
    });
  });
}
