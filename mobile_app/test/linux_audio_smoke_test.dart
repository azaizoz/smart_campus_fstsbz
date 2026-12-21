import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

/// Smoke test for the Linux audio backend (just_audio on libmpv).
/// Skipped unless run on Linux with libmpv installed
/// (`sudo dnf install mpv-libs` on Fedora) and a sample file at
/// /tmp/test-music/tone.mp3, e.g.:
///   ffmpeg -f lavfi -i sine=frequency=440:duration=5 \
///     -codec:a libmp3lame /tmp/test-music/tone.mp3
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('linux just_audio via libmpv plays a local file', () async {
    if (!Platform.isLinux) return;
    if (!File('/tmp/test-music/tone.mp3').existsSync()) {
      markTestSkipped('no /tmp/test-music/tone.mp3 sample');
      return;
    }
    try {
      JustAudioMediaKit.ensureInitialized(linux: true, windows: false);
    } catch (_) {
      markTestSkipped('libmpv not installed (dnf install mpv-libs)');
      return;
    }
    final player = AudioPlayer();
    final duration = await player.setFilePath('/tmp/test-music/tone.mp3');
    expect(duration, isNotNull);
    expect(duration!.inSeconds, greaterThanOrEqualTo(4));
    await player.play();
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(player.playing, isTrue);
    expect(player.position.inMilliseconds, greaterThan(500));
    await player.stop();
    await player.dispose();
  }, timeout: const Timeout(Duration(seconds: 60)));
}
