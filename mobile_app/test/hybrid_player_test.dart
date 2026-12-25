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
  int starts = 0;
  int pauses = 0;
  @override
  Future<void> toggleMusic() async {
    toggles++;
  }

  @override
  Future<void> start() async {
    starts++;
  }

  @override
  Future<void> pause() async {
    pauses++;
  }
}

const _track = MusicTrack(
    path: '/tmp/song.mp3',
    name: 'SZA - Open Arms (Official Audio) ft. Travis Scott',
    source: 'folder',
    durationMs: 180000);
const _track2 =
    MusicTrack(path: '/tmp/other.mp3', name: 'Autre morceau', source: 'folder');

PomodoroState _state(
        {MusicTrack? track = _track,
        bool playing = true,
        bool running = false,
        int remaining = 25 * 60,
        int total = 25 * 60,
        PomodoroPhase phase = PomodoroPhase.focus}) =>
    PomodoroState(
        stats: FocusStats(),
        currentTrack: track,
        queue: const [_track, _track2],
        queueIndex: 0,
        musicPlaying: playing,
        musicPosition: const Duration(seconds: 30),
        musicDuration: const Duration(minutes: 3),
        running: running,
        remainingSeconds: remaining,
        totalSeconds: total,
        phase: phase);

int opens = 0;

Future<_Fake> _pump(WidgetTester tester, Size size, String path,
    {bool hideOnPomodoro = true, PomodoroState? state}) async {
  opens = 0;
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
              onOpenFocus: () => opens++,
              child: const SizedBox.expand()))));
  await tester.pump(const Duration(milliseconds: 400));
  return fake;
}

void main() {
  testWidgets(
      'phone elsewhere: round bubble + Pomodoro ring; tap is '
      'play/pause, long-press opens Focus', (tester) async {
    final fake = await _pump(tester, const Size(390, 844), '/home',
        state: _state(running: true, remaining: 750, total: 1500));
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-player-bar')), findsNothing);
    // Round again, not the 238px pill.
    expect(tester.getSize(find.byKey(const ValueKey('music-bubble'))),
        const Size(musicBubbleSize, musicBubbleSize));
    // Ring = remaining fraction (750/1500), sky while focusing.
    final ring = tester.widget<CircularProgressIndicator>(
        find.byKey(const ValueKey('music-bubble-ring')));
    expect(ring.value, 0.5);
    expect(ring.color, const Color(0xFF38BDF8));
    // Both music + timer active: tap toggles the music only,
    // the timer keeps running (existing semantics).
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.toggles, 1);
    expect(fake.pauses, 0);
    expect(opens, 0);
    await tester.longPress(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(opens, 1);
    expect(fake.toggles, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'desktop elsewhere: round bubble; tap play/pause, '
      'long-press opens Focus', (tester) async {
    final fake = await _pump(tester, const Size(1440, 840), '/emploi');
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('music-bubble'))),
        const Size(musicBubbleSize, musicBubbleSize));
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.toggles, 1);
    expect(opens, 0);
    await tester.longPress(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(opens, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'timer only (no track): bubble with timer icon and ring; '
      'tap pauses/resumes timer', (tester) async {
    final fake = await _pump(tester, const Size(390, 844), '/home',
        state:
            _state(track: null, playing: false, running: true, remaining: 600));
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    final ring = tester.widget<CircularProgressIndicator>(
        find.byKey(const ValueKey('music-bubble-ring')));
    expect(ring.value, closeTo(600 / 1500, 0.001));
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.pauses, 1);
    expect(fake.toggles, 0);
    expect(opens, 0);
    await tester.longPress(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(opens, 1);
  });

  testWidgets('paused timer: amber ring; break: green ring', (tester) async {
    final fake = await _pump(tester, const Size(390, 844), '/home',
        state: _state(track: null, playing: false, remaining: 600));
    var ring = tester.widget<CircularProgressIndicator>(
        find.byKey(const ValueKey('music-bubble-ring')));
    expect(ring.color, const Color(0xFFF59E0B));
    // Paused timer only: tap resumes the timer, no navigation.
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.starts, 1);
    expect(opens, 0);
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
