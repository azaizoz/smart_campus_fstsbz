import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/pomodoro/pomodoro_logic.dart';

void main() {
  // Short durations so the whole cycle is testable: 60s focus, 10s
  // break, 30s long break.
  const config = PomodoroConfig(
    focusSeconds: 60,
    breakSeconds: 10,
    longBreakSeconds: 30,
  );
  final t0 = DateTime(2026, 12, 19, 10, 0, 0);

  group('PomodoroEngine', () {
    test('starts, counts down from the timestamp, pauses and resumes', () {
      final engine = PomodoroEngine(config: config);
      expect(engine.phase, PomodoroPhase.focus);
      expect(engine.remainingAt(t0), 60);

      engine.start(t0);
      expect(engine.running, isTrue);
      expect(engine.remainingAt(t0.add(const Duration(seconds: 25))), 35);
      expect(engine.progressAt(t0.add(const Duration(seconds: 30))), 0.5);

      engine.pause(t0.add(const Duration(seconds: 25)));
      expect(engine.running, isFalse);
      // Paused: time passing changes nothing.
      expect(engine.remainingAt(t0.add(const Duration(hours: 2))), 35);

      engine.start(t0.add(const Duration(hours: 2)));
      expect(
          engine.remainingAt(
              t0.add(const Duration(hours: 2, seconds: 35))),
          0);
    });

    test('focus completion moves to a short break and adds a dot', () {
      final engine = PomodoroEngine(config: config)..start(t0);
      final event =
          engine.checkTransition(t0.add(const Duration(seconds: 60)));
      expect(event, PomodoroEvent.focusCompleted);
      expect(engine.phase, PomodoroPhase.shortBreak);
      expect(engine.completedInCycle, 1);
      // The break auto-starts live.
      expect(engine.running, isTrue);
      expect(engine.remainingAt(t0.add(const Duration(seconds: 65))), 5);

      final breakEvent =
          engine.checkTransition(t0.add(const Duration(seconds: 70)));
      expect(breakEvent, PomodoroEvent.breakCompleted);
      expect(engine.phase, PomodoroPhase.focus);
      expect(engine.completedInCycle, 1);
    });

    test('no transition before the end time', () {
      final engine = PomodoroEngine(config: config)..start(t0);
      expect(engine.checkTransition(t0.add(const Duration(seconds: 59))),
          isNull);
      expect(engine.phase, PomodoroPhase.focus);
    });

    test('long break (15 min default) after 4 completed sessions', () {
      final engine = PomodoroEngine(config: config);
      var now = t0;
      for (var i = 0; i < 4; i++) {
        engine.start(now);
        now = now.add(const Duration(seconds: 60));
        expect(engine.checkTransition(now), PomodoroEvent.focusCompleted);
        if (i < 3) {
          expect(engine.phase, PomodoroPhase.shortBreak);
          now = now.add(const Duration(seconds: 10));
          expect(engine.checkTransition(now), PomodoroEvent.breakCompleted);
        }
      }
      expect(engine.completedInCycle, 4);
      expect(engine.phase, PomodoroPhase.longBreak);
      expect(engine.totalSeconds, 30);

      // After the long break the cycle (dots) resets.
      now = now.add(const Duration(seconds: 30));
      expect(engine.checkTransition(now), PomodoroEvent.breakCompleted);
      expect(engine.phase, PomodoroPhase.focus);
      expect(engine.completedInCycle, 0);
    });

    test('default long break is 15 minutes', () {
      expect(const PomodoroConfig().longBreakSeconds, 15 * 60);
      expect(const PomodoroConfig().durationFor(PomodoroPhase.longBreak),
          15 * 60);
    });

    test('skip does not count the session nor add a dot', () {
      final engine = PomodoroEngine(config: config)..start(t0);
      engine.skip(t0.add(const Duration(seconds: 20)));
      expect(engine.phase, PomodoroPhase.shortBreak);
      expect(engine.completedInCycle, 0);
      expect(engine.running, isTrue); // next phase starts immediately

      engine.skip(t0.add(const Duration(seconds: 25)));
      expect(engine.phase, PomodoroPhase.focus);
      expect(engine.completedInCycle, 0);
    });

    test('reset returns to a fresh focus phase', () {
      final engine = PomodoroEngine(config: config)..start(t0);
      engine.checkTransition(t0.add(const Duration(seconds: 60)));
      engine.reset();
      expect(engine.phase, PomodoroPhase.focus);
      expect(engine.completedInCycle, 0);
      expect(engine.running, isFalse);
      expect(engine.remainingAt(t0), 60);
    });

    test('restore after app kill: finished phase counted, next waits',
        () {
      final engine = PomodoroEngine(config: config)..start(t0);
      final restored = PomodoroEngine.fromJson(
          jsonDecode(jsonEncode(engine.toJson())) as Map<String, dynamic>);
      expect(restored.running, isTrue);
      expect(restored.endTime, engine.endTime);

      // App reopened an hour later: focus is complete, break is
      // waiting (not silently elapsed).
      final event = restored.checkTransition(
        t0.add(const Duration(hours: 1)),
        autoStartNext: false,
      );
      expect(event, PomodoroEvent.focusCompleted);
      expect(restored.phase, PomodoroPhase.shortBreak);
      expect(restored.running, isFalse);
      expect(restored.remainingAt(t0.add(const Duration(hours: 1))), 10);
    });

    test('JSON round-trip keeps config and state', () {
      final engine = PomodoroEngine(
          config: PomodoroConfig.fromMinutes(50, 10),
          completedInCycle: 2)
        ..start(t0);
      engine.pause(t0.add(const Duration(minutes: 5)));
      final restored = PomodoroEngine.fromJson(
          jsonDecode(jsonEncode(engine.toJson())) as Map<String, dynamic>);
      expect(restored.config.focusMinutes, 50);
      expect(restored.config.breakMinutes, 10);
      expect(restored.completedInCycle, 2);
      expect(restored.remainingSeconds, 45 * 60);
    });
  });

  group('FocusStats', () {
    final today = DateTime(2026, 12, 19, 12);

    test('records sessions, minutes and per-matière minutes', () {
      final stats = FocusStats();
      stats.record(date: today, minutes: 25, matiere: 'Algorithmique');
      stats.record(date: today, minutes: 25, matiere: 'Algorithmique');
      stats.record(date: today, minutes: 50, matiere: 'Base de données');
      expect(stats.sessionsOn(today), 3);
      expect(stats.minutesOn(today), 100);
      expect(stats.topMatieres().first.key, 'Algorithmique');
      expect(stats.topMatieres().first.value, 50);
    });

    test('week chart is 7 days ending today', () {
      final stats = FocusStats();
      stats.record(
          date: today.subtract(const Duration(days: 6)), minutes: 25);
      stats.record(date: today, minutes: 50);
      final week = stats.last7DaysMinutes(today);
      expect(week.length, 7);
      expect(week.first, 25);
      expect(week.last, 50);
      expect(week[3], 0);
    });

    test('streak counts consecutive days, survives an empty today', () {
      final stats = FocusStats();
      for (var i = 1; i <= 3; i++) {
        stats.record(date: today.subtract(Duration(days: i)), minutes: 25);
      }
      // Nothing today yet: streak from yesterday still counts.
      expect(stats.streak(today), 3);
      stats.record(date: today, minutes: 25);
      expect(stats.streak(today), 4);
      // A gap breaks it.
      expect(stats.streak(today.add(const Duration(days: 3))), 0);
    });

    test('JSON persistence round-trip', () {
      final stats = FocusStats()
        ..record(date: today, minutes: 25, matiere: 'Algorithmique');
      final restored = FocusStats.fromJson(
          jsonDecode(jsonEncode(stats.toJson())) as Map<String, dynamic>);
      expect(restored.sessionsOn(today), 1);
      expect(restored.minutesOn(today), 25);
      expect(restored.minutesByMatiere['Algorithmique'], 25);
    });
  });
}
