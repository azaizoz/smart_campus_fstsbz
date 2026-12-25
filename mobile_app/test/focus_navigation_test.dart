import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mon_campus/core/platform.dart';
import 'package:mon_campus/features/exams/exams_provider.dart';
import 'package:mon_campus/features/matieres/matieres_provider.dart';
import 'package:mon_campus/features/pomodoro/desktop_player.dart';
import 'package:mon_campus/features/pomodoro/pomodoro_logic.dart';
import 'package:mon_campus/features/pomodoro/pomodoro_provider.dart';
import 'package:mon_campus/features/pomodoro/pomodoro_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePomodoro extends PomodoroNotifier {
  _FakePomodoro(super.ref, PomodoroState s) {
    state = s;
  }
  void setS(PomodoroState s) => state = s;
  int toggles = 0;
  int starts = 0;
  int pauses = 0;
  int resets = 0;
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

  @override
  Future<void> reset() async {
    resets++;
  }

  @override
  Future<Uint8List?> trackArtwork(MusicTrack track) async => null;
}

class _FakeExams extends ExamsNotifier {
  _FakeExams(super.ref) {
    state = const ExamsState();
  }
  @override
  Future<void> loadExams() async {}
}

PomodoroState _state() {
  final tracks = [
    for (var i = 0; i < 20; i++)
      MusicTrack(
          path: '/tmp/song$i.mp3',
          name: 'Morceau $i',
          artist: 'Artiste $i',
          source: 'folder',
          durationMs: 180000),
  ];
  return PomodoroState(
    stats: FocusStats(),
    running: true,
    remainingSeconds: 22 * 60 + 22,
    totalSeconds: 25 * 60,
    playlist: tracks,
    libraryStatus: MusicLibraryStatus.granted,
    currentTrack: tracks.first,
    currentTrackIndex: 0,
    queue: tracks,
    queueIndex: 0,
    musicPlaying: true,
    musicDuration: const Duration(minutes: 3),
  );
}

Future<_FakePomodoro> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(392, 872);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late _FakePomodoro fake;
  late final GoRouter router;
  router = GoRouter(initialLocation: '/accueil', routes: [
    GoRoute(
      path: '/accueil',
      builder: (context, state) => DesktopPlayerShell(
        currentPath: '/accueil',
        hideOnPomodoro: true,
        // Same wiring as app.dart: push, not go.
        onOpenFocus: () => router.push('/pomodoro'),
        child: Scaffold(
          body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Accueil test'),
              ElevatedButton(
                onPressed: () => context.push('/pomodoro'),
                child: const Text('Ouvrir Focus'),
              ),
            ]),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/pomodoro',
      builder: (context, state) => const PomodoroScreen(initialPage: 1),
    ),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      pomodoroProvider.overrideWith((ref) {
        fake = _FakePomodoro(ref, _state());
        Future.delayed(
            const Duration(milliseconds: 100), () => fake.setS(_state()));
        return fake;
      }),
      examsProvider.overrideWith((ref) => _FakeExams(ref)),
      matieresProvider.overrideWith((ref) => const []),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pump(const Duration(milliseconds: 500));
  return fake;
}

void main() {
  testWidgets(
      'bubble tap play/pause (no nav); long-press -> Focus '
      '-> back arrow -> Accueil', (tester) async {
    final fake = await _pump(tester);
    expect(find.text('Accueil test'), findsOneWidget);
    expect(find.byKey(const ValueKey('music-bubble')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('music-bubble')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.toggles, 1);
    expect(find.text('Accueil test'), findsOneWidget);
    await tester.longPress(find.byKey(const ValueKey('music-bubble')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retour'), findsOneWidget);
    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(find.text('Accueil test'), findsOneWidget);
    // Flush the auth secret-store timeout timer created in _load.
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('normal entry -> Focus -> back arrow -> Accueil', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Ouvrir Focus'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retour'), findsOneWidget);
    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(find.text('Accueil test'), findsOneWidget);
    // Flush the auth secret-store timeout timer created in _load.
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('bubble long-press -> Focus -> system back -> Accueil',
      (tester) async {
    await _pump(tester);
    await tester.longPress(find.byKey(const ValueKey('music-bubble')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retour'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Accueil test'), findsOneWidget);
    // Flush the auth secret-store timeout timer created in _load.
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Musique locale: list gets the space, 5-6 rows visible',
      (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Ouvrir Focus'));
    await tester.pumpAndSettle();
    final listRect =
        tester.getRect(find.byKey(const ValueKey('local-music-list')));
    final playerRect =
        tester.getRect(find.byKey(const ValueKey('music-player-card')));
    // Test host is Linux: no sticky timer strip (Android/Windows
    // official-player only, 62px with its gap). Subtract it to
    // get the Android list height on the same phone size.
    final androidListHeight = listRect.height - 62;
    // ignore: avoid_print
    print('LAYOUT list=${listRect.height} androidList=$androidListHeight '
        'player=${playerRect.height}');
    expect(androidListHeight, greaterThanOrEqualTo(320));
    var visible = 0;
    for (var i = 0; i < 20; i++) {
      final finder = find.text('Morceau $i');
      if (finder.evaluate().isEmpty) continue;
      final rect = tester.getRect(finder.first);
      if (rect.top >= listRect.top && rect.bottom <= listRect.bottom) {
        visible++;
      }
    }
    // ignore: avoid_print
    print('LAYOUT visibleRows=$visible');
    expect(visible, greaterThanOrEqualTo(6));
    // Controls preserved.
    expect(find.byIcon(Icons.search), findsWidgets);
    expect(find.text('Plus récents'), findsOneWidget);
    expect(find.text('Ajouter des fichiers'), findsOneWidget);
    expect(find.byIcon(Icons.shuffle), findsOneWidget);
    expect(find.byIcon(Icons.repeat), findsOneWidget);
    // Flush the auth secret-store timeout timer created in _load.
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'timer strip: Focus ring -> Pomodoro; reset/pause '
      'do not navigate', (tester) async {
    // Test host is Linux: force the official-player surfaces so
    // the sticky timer strip renders like on Android/Windows.
    officialYouTubePlayerOverrideForTest = true;
    addTearDown(() => officialYouTubePlayerOverrideForTest = null);
    final fake = await _pump(tester);
    await tester.tap(find.text('Ouvrir Focus'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sticky-timer-card')), findsOneWidget);
    // Reset and pause keep their behaviour, no navigation.
    await tester.tap(find.byKey(const ValueKey('sticky-timer-reset')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.resets, 1);
    expect(find.byKey(const ValueKey('sticky-timer-card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sticky-timer-play-pause')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.pauses, 1);
    expect(find.byKey(const ValueKey('sticky-timer-card')), findsOneWidget);
    // Focus ring/label returns to the Pomodoro page.
    await tester.tap(find.byKey(const ValueKey('sticky-timer-focus-ring')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sticky-timer-card')), findsNothing);
    expect(find.byKey(const ValueKey('local-music-list')), findsNothing);
    // Flush the auth secret-store timeout timer created in _load.
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });
}
