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
  int toggles = 0;
  @override
  Future<void> toggleMusic() async {
    toggles++;
  }
}

const _track = MusicTrack(
    path: '/tmp/song.mp3',
    name: 'SZA - Open Arms (Official Audio) ft. Travis Scott',
    source: 'folder',
    durationMs: 180000);
const _track2 =
    MusicTrack(path: '/tmp/other.mp3', name: 'Autre morceau', source: 'folder');

PomodoroState _state({MusicTrack? track = _track, bool playing = true}) =>
    PomodoroState(
        stats: FocusStats(),
        currentTrack: track,
        queue: const [_track, _track2],
        queueIndex: 0,
        musicPlaying: playing,
        musicPosition: const Duration(seconds: 30),
        musicDuration: const Duration(minutes: 3));

Future<_Fake> _pump(WidgetTester tester, Size size, String path,
    {bool hideOnPomodoro = true, PomodoroState? state}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late _Fake fake;
  await tester.pumpWidget(ProviderScope(
      overrides: [
        pomodoroProvider.overrideWith((ref) {
          // The real notifier finishes loading after construction and
          // overwrites state; re-apply the fixture like the existing
          // fullscreen test does.
          fake = _Fake(ref, state ?? _state());
          Future.delayed(const Duration(milliseconds: 100),
              () => fake.setS(state ?? _state()));
          return fake;
        }),
      ],
      child: MaterialApp(
          home: DesktopPlayerShell(
              currentPath: path,
              hideOnPomodoro: hideOnPomodoro,
              child: const SizedBox.expand()))));
  await tester.pump(const Duration(milliseconds: 400));
  return fake;
}

void main() {
  testWidgets('phone elsewhere: bubble, no bar; tap is play/pause only',
      (tester) async {
    final fake = await _pump(tester, const Size(390, 844), '/home');
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-player-bar')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.toggles, 1);
    expect(find.byKey(const ValueKey('music-bubble-mini')), findsNothing);
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.toggles, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop elsewhere: bubble, no bar; tap is play/pause only',
      (tester) async {
    final fake = await _pump(tester, const Size(1440, 840), '/emploi');
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-player-bar')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.toggles, 1);
    expect(find.byKey(const ValueKey('music-bubble-mini')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop Focus: full bar, no bubble', (tester) async {
    await _pump(tester, const Size(1440, 840), '/pomodoro',
        hideOnPomodoro: false);
    expect(find.byKey(const ValueKey('desktop-player-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('music-bubble')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('global shell in Focus: neither (embedded shell owns it)',
      (tester) async {
    await _pump(tester, const Size(390, 844), '/pomodoro');
    expect(find.byKey(const ValueKey('music-bubble')), findsNothing);
    expect(find.byKey(const ValueKey('desktop-player-bar')), findsNothing);
  });

  testWidgets('no track / login: no bubble', (tester) async {
    await _pump(tester, const Size(390, 844), '/home',
        state: _state(track: null, playing: false));
    expect(find.byKey(const ValueKey('music-bubble')), findsNothing);
  });

  testWidgets('login: no bubble', (tester) async {
    await _pump(tester, const Size(390, 844), '/login');
    expect(find.byKey(const ValueKey('music-bubble')), findsNothing);
  });

  testWidgets('bubble drags and snaps to the nearest edge', (tester) async {
    await _pump(tester, const Size(390, 844), '/home');
    final before =
        tester.getTopLeft(find.byKey(const ValueKey('music-bubble')));
    expect(before.dx, greaterThan(300)); // default bottom-end corner
    final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('music-bubble'))));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-26, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final after = tester.getTopLeft(find.byKey(const ValueKey('music-bubble')));
    expect(after.dx, 14); // snapped to the left edge
    expect(after.dy, lessThan(before.dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('drag to ✕ hides until next track', (tester) async {
    final fake = await _pump(tester, const Size(390, 844), '/home');
    // Bubble default centre ~(345, 709); dismiss target (195, 790).
    await tester.drag(
        find.byKey(const ValueKey('music-bubble')), const Offset(-150, 81));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('music-bubble')), findsNothing);
    // Next track brings it back.
    fake.setS(_state(track: _track2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
