/// Pure Pomodoro logic — no Flutter, no plugins, fully unit-testable.
///
/// The timer is timestamp-based: while running it stores an [endTime]
/// and the remaining time is always recomputed from the clock, so it
/// survives backgrounding and even an app kill (the provider persists
/// the engine and restores it on launch).
library;

enum PomodoroPhase { focus, shortBreak, longBreak }

/// What just finished when a phase transition happens.
enum PomodoroEvent { focusCompleted, breakCompleted }

class PomodoroConfig {
  final int focusSeconds;
  final int breakSeconds;
  final int longBreakSeconds;

  const PomodoroConfig({
    this.focusSeconds = 25 * 60,
    this.breakSeconds = 5 * 60,
    this.longBreakSeconds = 15 * 60,
  });

  factory PomodoroConfig.fromMinutes(int focus, int breakMinutes) =>
      PomodoroConfig(focusSeconds: focus * 60, breakSeconds: breakMinutes * 60);

  int get focusMinutes => (focusSeconds / 60).round();
  int get breakMinutes => (breakSeconds / 60).round();

  int durationFor(PomodoroPhase phase) => switch (phase) {
        PomodoroPhase.focus => focusSeconds,
        PomodoroPhase.shortBreak => breakSeconds,
        PomodoroPhase.longBreak => longBreakSeconds,
      };

  Map<String, dynamic> toJson() => {
        'focusSeconds': focusSeconds,
        'breakSeconds': breakSeconds,
        'longBreakSeconds': longBreakSeconds,
      };

  factory PomodoroConfig.fromJson(Map<String, dynamic> json) =>
      PomodoroConfig(
        focusSeconds: (json['focusSeconds'] as num?)?.toInt() ?? 25 * 60,
        breakSeconds: (json['breakSeconds'] as num?)?.toInt() ?? 5 * 60,
        longBreakSeconds:
            (json['longBreakSeconds'] as num?)?.toInt() ?? 15 * 60,
      );
}

class PomodoroEngine {
  PomodoroConfig config;
  PomodoroPhase phase;

  /// Focus sessions completed in the current 4-cycle (the dots).
  int completedInCycle;

  bool running;

  /// When the current phase ends (only while [running]).
  DateTime? endTime;

  /// Remaining seconds while paused / not started yet.
  int remainingSeconds;

  PomodoroEngine({
    this.config = const PomodoroConfig(),
    this.phase = PomodoroPhase.focus,
    this.completedInCycle = 0,
    this.running = false,
    this.endTime,
    int? remainingSeconds,
  }) : remainingSeconds = remainingSeconds ?? config.focusSeconds;

  int get totalSeconds => config.durationFor(phase);

  /// True when the current phase has not been started at all.
  bool get isIdle => !running && remainingSeconds >= totalSeconds;

  int remainingAt(DateTime now) {
    if (!running || endTime == null) return remainingSeconds;
    final left = endTime!.difference(now).inSeconds;
    return left < 0 ? 0 : left;
  }

  double progressAt(DateTime now) {
    if (totalSeconds <= 0) return 0;
    final done = 1 - remainingAt(now) / totalSeconds;
    return done.clamp(0.0, 1.0);
  }

  void start(DateTime now) {
    if (running) return;
    if (remainingSeconds <= 0) remainingSeconds = totalSeconds;
    endTime = now.add(Duration(seconds: remainingSeconds));
    running = true;
  }

  void pause(DateTime now) {
    if (!running) return;
    remainingSeconds = remainingAt(now);
    running = false;
    endTime = null;
  }

  /// Back to a fresh focus phase, dots cleared.
  void reset() {
    phase = PomodoroPhase.focus;
    completedInCycle = 0;
    running = false;
    endTime = null;
    remainingSeconds = config.focusSeconds;
  }

  /// Change durations. Only meaningful while not running: the current
  /// phase restarts at its full (new) duration.
  void setConfig(PomodoroConfig newConfig) {
    config = newConfig;
    if (!running) {
      remainingSeconds = totalSeconds;
    }
  }

  PomodoroPhase get _nextPhaseAfterFocus =>
      (completedInCycle > 0 && completedInCycle % 4 == 0)
          ? PomodoroPhase.longBreak
          : PomodoroPhase.shortBreak;

  void _enterPhase(PomodoroPhase next, DateTime now,
      {required bool autoStart}) {
    phase = next;
    remainingSeconds = totalSeconds;
    if (autoStart) {
      endTime = now.add(Duration(seconds: remainingSeconds));
      running = true;
    } else {
      endTime = null;
      running = false;
    }
  }

  /// Move to the next phase without counting the current one as
  /// completed (skipping a focus session records no stats, no dot).
  /// If the timer was running, the next phase starts immediately.
  void skip(DateTime now) {
    final wasRunning = running;
    if (phase == PomodoroPhase.focus) {
      // A skipped focus still leads to a break; a long break only
      // follows 4 *completed* sessions.
      _enterPhase(PomodoroPhase.shortBreak, now, autoStart: wasRunning);
    } else {
      if (phase == PomodoroPhase.longBreak) completedInCycle = 0;
      _enterPhase(PomodoroPhase.focus, now, autoStart: wasRunning);
    }
  }

  /// Called on every tick (and once on restore). If the running phase
  /// has reached its end, completes it and returns what finished.
  ///
  /// [autoStartNext] is true for a live transition (the break starts
  /// right away). On restore after the app was killed it is false:
  /// the finished phase is counted, but the next one waits for the
  /// student instead of pretending it already elapsed.
  PomodoroEvent? checkTransition(DateTime now,
      {bool autoStartNext = true}) {
    if (!running || endTime == null) return null;
    if (now.isBefore(endTime!)) return null;
    if (phase == PomodoroPhase.focus) {
      completedInCycle += 1;
      _enterPhase(_nextPhaseAfterFocus, now, autoStart: autoStartNext);
      return PomodoroEvent.focusCompleted;
    }
    if (phase == PomodoroPhase.longBreak) completedInCycle = 0;
    _enterPhase(PomodoroPhase.focus, now, autoStart: autoStartNext);
    return PomodoroEvent.breakCompleted;
  }

  Map<String, dynamic> toJson() => {
        'config': config.toJson(),
        'phase': phase.name,
        'completedInCycle': completedInCycle,
        'running': running,
        'endTime': endTime?.toIso8601String(),
        'remainingSeconds': remainingSeconds,
      };

  factory PomodoroEngine.fromJson(Map<String, dynamic> json) {
    final config = PomodoroConfig.fromJson(
        (json['config'] as Map?)?.cast<String, dynamic>() ?? const {});
    final phase = PomodoroPhase.values.firstWhere(
      (p) => p.name == json['phase'],
      orElse: () => PomodoroPhase.focus,
    );
    return PomodoroEngine(
      config: config,
      phase: phase,
      completedInCycle: (json['completedInCycle'] as num?)?.toInt() ?? 0,
      running: json['running'] == true,
      endTime: json['endTime'] is String
          ? DateTime.tryParse(json['endTime'] as String)
          : null,
      remainingSeconds: (json['remainingSeconds'] as num?)?.toInt() ??
          config.durationFor(phase),
    );
  }
}

/// Local focus statistics, persisted as JSON in SharedPreferences.
/// Only *completed* focus sessions are recorded.
class FocusStats {
  final Map<String, int> minutesByDay;
  final Map<String, int> sessionsByDay;
  final Map<String, int> minutesByMatiere;

  FocusStats({
    Map<String, int>? minutesByDay,
    Map<String, int>? sessionsByDay,
    Map<String, int>? minutesByMatiere,
  })  : minutesByDay = minutesByDay ?? {},
        sessionsByDay = sessionsByDay ?? {},
        minutesByMatiere = minutesByMatiere ?? {};

  static String dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void record({
    required DateTime date,
    required int minutes,
    String? matiere,
  }) {
    final key = dayKey(date);
    minutesByDay[key] = (minutesByDay[key] ?? 0) + minutes;
    sessionsByDay[key] = (sessionsByDay[key] ?? 0) + 1;
    final name = matiere?.trim();
    if (name != null && name.isNotEmpty) {
      minutesByMatiere[name] = (minutesByMatiere[name] ?? 0) + minutes;
    }
  }

  int minutesOn(DateTime date) => minutesByDay[dayKey(date)] ?? 0;
  int sessionsOn(DateTime date) => sessionsByDay[dayKey(date)] ?? 0;

  /// Focus minutes for the last 7 days, oldest first, today last.
  List<int> last7DaysMinutes(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return List.generate(
        7, (i) => minutesOn(today.subtract(Duration(days: 6 - i))));
  }

  /// Consecutive days with at least one completed session, counting
  /// today if done, otherwise starting from yesterday (the streak is
  /// not broken until a full day passes with nothing).
  int streak(DateTime now) {
    var day = DateTime(now.year, now.month, now.day);
    if (sessionsOn(day) == 0) {
      day = day.subtract(const Duration(days: 1));
      if (sessionsOn(day) == 0) return 0;
    }
    var count = 0;
    while (sessionsOn(day) > 0) {
      count += 1;
      day = day.subtract(const Duration(days: 1));
    }
    return count;
  }

  /// Matières sorted by focus minutes, biggest first.
  List<MapEntry<String, int>> topMatieres([int limit = 3]) {
    final entries = minutesByMatiere.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(limit).toList();
  }

  Map<String, dynamic> toJson() => {
        'minutesByDay': minutesByDay,
        'sessionsByDay': sessionsByDay,
        'minutesByMatiere': minutesByMatiere,
      };

  factory FocusStats.fromJson(Map<String, dynamic> json) {
    Map<String, int> parse(Object? raw) => raw is Map
        ? raw.map((k, v) => MapEntry('$k', (v as num?)?.toInt() ?? 0))
        : {};
    return FocusStats(
      minutesByDay: parse(json['minutesByDay']),
      sessionsByDay: parse(json['sessionsByDay']),
      minutesByMatiere: parse(json['minutesByMatiere']),
    );
  }
}
