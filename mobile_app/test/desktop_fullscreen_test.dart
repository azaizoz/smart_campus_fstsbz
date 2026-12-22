import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/pomodoro/desktop_player.dart';
import 'package:mon_campus/features/pomodoro/pomodoro_logic.dart';
import 'package:mon_campus/features/pomodoro/pomodoro_provider.dart';

class _Fake extends PomodoroNotifier {
  _Fake(super.ref, PomodoroState s) {
    state = s;
  }
  void setS(PomodoroState s) => state = s;
}

void main() {
  const yt = MusicTrack(
      path: 'abc',
      name: 'Mix lofi calme',
      artist: 'Lofi Girl',
      source: 'youtube',
      artworkUrl: 'https://i.ytimg.com/vi/abc/hqdefault.jpg',
      durationMs: 100000);
  const local = MusicTrack(
      path: '/tmp/song.mp3',
      name: 'SZA - Open Arms (Official Audio) ft. Travis Scott',
      source: 'folder',
      durationMs: 100000);
  for (final (size, track) in [
    (const Size(1440, 840), yt),
    (const Size(1366, 768), yt),
    (const Size(1920, 1080), yt),
    (const Size(1100, 600), local),
    (const Size(1280, 720), local),
  ]) {
    testWidgets('fullscreen $size ${track.source}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = PomodoroState(
          stats: FocusStats(),
          currentTrack: track,
          queue: [track, yt, local],
          queueIndex: 0,
          musicPlaying: true,
          musicDuration: const Duration(minutes: 3));
      await tester.pumpWidget(ProviderScope(
          overrides: [
            pomodoroProvider.overrideWith((ref) {
              final n = _Fake(ref, s);
              Future.delayed(
                  const Duration(milliseconds: 100), () => n.setS(s));
              return n;
            }),
          ],
          child: const MaterialApp(
              home: DesktopPlayerShell(child: SizedBox.expand()))));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.open_in_full));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('desktop-fullscreen-player')),
          findsOneWidget);
      expect(find.text(track.name), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
