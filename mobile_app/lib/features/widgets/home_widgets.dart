import '../../core/services/user_scope.dart';
import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../core/contracts/models.dart';
import '../../core/platform.dart';
import '../pomodoro/pomodoro_logic.dart';

/// Android home-screen widgets (preview approved 2026-12-19).
///
/// The widgets themselves are native Kotlin RemoteViews; they never
/// run Flutter and never hit the network. This service writes a
/// small local snapshot (SharedPreferences through home_widget)
/// whenever the underlying data changes, and asks Android to redraw.
/// Grades are deliberately never written here: the home screen is
/// visible to anyone holding the phone.
class HomeWidgets {
  HomeWidgets._();

  static const _pkg = 'tn.fstsbz.moncampus';
  static const nextCourseProvider = '$_pkg.NextCourseWidgetProvider';
  static const emploiProvider = '$_pkg.EmploiWidgetProvider';
  static const dsProvider = '$_pkg.DsWidgetProvider';
  static const focusProvider = '$_pkg.FocusWidgetProvider';

  static const _allProviders = [
    nextCourseProvider,
    emploiProvider,
    dsProvider,
    focusProvider,
  ];

  static Future<void> _save(Map<String, Object?> values) async {
    if (isLinuxDesktop) return; // no home-screen widgets on desktop
    try {
      for (final entry in values.entries) {
        await HomeWidget.saveWidgetData(entry.key, entry.value);
      }
      await HomeWidget.saveWidgetData(
          'updated_at', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // Widgets are a bonus surface; never break the app for them.
    }
  }

  static Future<void> _update(List<String> providers) async {
    if (isLinuxDesktop) return;
    try {
      for (final provider in providers) {
        await HomeWidget.updateWidget(qualifiedAndroidName: provider);
      }
    } catch (_) {}
  }

  /// Ask Android to pin a widget (Plus screen button). Returns false
  /// when the launcher does not support pinning; the student can
  /// still add widgets from the launcher's own widget list.
  static Future<bool> requestPin(String provider) async {
    if (isLinuxDesktop) return false;
    try {
      final supported = await HomeWidget.isRequestPinWidgetSupported();
      if (supported != true) return false;
      await HomeWidget.requestPinWidget(qualifiedAndroidName: provider);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Logout: wipe every personal value, widgets show "Connecte-toi".
  static Future<void> clear() async {
    await _save({
      'logged_in': false,
      'next_title': '',
      'next_meta': '',
      'next_after': '',
      'today_rows': '[]',
      'today_extra': 0,
      'ds_title': '',
      'ds_meta': '',
      'focus_subject': '',
      'music_title': '',
      'music_artist': '',
      'music_cover': '',
      'music_playing': false,
      'focus_running': false,
    });
    await _update(_allProviders);
  }

  static Future<void> syncTimetable({
    required List<TimetableEntry> entries,
    required List<ClassCancellation> cancellations,
    required Map<String, String> presenceByOccurrence,
    required bool isAr,
    DateTime? now,
  }) async {
    final snapshot = buildTimetableSnapshot(
      entries: entries,
      cancellations: cancellations,
      presenceByOccurrence: presenceByOccurrence,
      isAr: isAr,
      now: now ?? DateTime.now(),
    );
    await _save({'logged_in': true, ...snapshot});
    await _update([nextCourseProvider, emploiProvider]);
  }

  static Future<void> syncExams({
    required List<Exam> exams,
    required bool isAr,
    DateTime? now,
  }) async {
    await _save({
      'logged_in': true,
      ...buildDsSnapshot(exams: exams, isAr: isAr, now: now ?? DateTime.now()),
    });
    await _update([dsProvider]);
  }

  static Future<void> syncFocus({
    required bool running,
    required PomodoroPhase phase,
    required int remainingSeconds,
    required String? matiere,
    required String? musicTitle,
    required String? musicArtist,
    required bool musicPlaying,
    required String? musicCoverPath,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    await _save({
      'logged_in': true,
      'focus_running': running,
      'focus_phase': phase.name,
      'focus_subject': matiere ?? '',
      'focus_remaining': remainingSeconds,
      'focus_end_epoch': running
          ? at.add(Duration(seconds: remainingSeconds)).millisecondsSinceEpoch
          : 0,
      'music_title': musicTitle ?? '',
      'music_artist': musicArtist ?? '',
      'music_playing': musicPlaying,
      'music_cover': musicCoverPath ?? '',
    });
    await _update([focusProvider]);
  }
}

String _hhmm(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _title(TimetableEntry e, bool isAr) =>
    isAr && e.courseTitleAr.isNotEmpty ? e.courseTitleAr : e.courseTitleFr;

String _prof(TimetableEntry e, bool isAr) =>
    isAr && e.professorNameAr.isNotEmpty
        ? e.professorNameAr
        : e.professorNameFr;

/// Pure snapshot builder (unit-tested): next course + today's rows.
Map<String, Object?> buildTimetableSnapshot({
  required List<TimetableEntry> entries,
  required List<ClassCancellation> cancellations,
  required Map<String, String> presenceByOccurrence,
  required bool isAr,
  required DateTime now,
}) {
  final cancelledKeys = {
    for (final c in cancellations) '${c.timetableEntryId}|${c.occurrenceDate}',
  };
  bool isCancelled(TimetableEntry e, DateTime day) =>
      cancelledKeys.contains('${e.id}|${_dateKey(day)}');

  // Today's rows, in start order, capped at 5 (+N autres).
  final today = DateTime(now.year, now.month, now.day);
  final todayEntries = entries.where((e) => e.dayOfWeek == now.weekday).toList()
    ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
  final nowMinute = now.hour * 60 + now.minute;
  final rows = <Map<String, Object?>>[];
  for (final e in todayEntries.take(5)) {
    final cancelled = isCancelled(e, today);
    final state = cancelled
        ? 'cancelled'
        : (nowMinute >= e.startMinute && nowMinute < e.endMinute)
            ? 'current'
            : (nowMinute >= e.endMinute ? 'past' : 'upcoming');
    rows.add({
      'time': _hhmm(e.startMinute),
      'title': _title(e, isAr),
      'room': e.roomLabel,
      'state': state,
      'presence': presenceByOccurrence['${e.id}|${_dateKey(today)}'] ?? '',
      'day': e.dayOfWeek,
    });
  }

  // Next occurrence in the coming 8 days (current session included).
  // A cancelled next session is shown as cancelled, with the session
  // after it named underneath (preview behaviour).
  ({TimetableEntry entry, DateTime day, bool cancelled})? next;
  ({TimetableEntry entry, DateTime day})? after;
  for (var offset = 0;
      offset < 8 && (next == null || after == null);
      offset++) {
    final day = today.add(Duration(days: offset));
    final dayEntries = entries.where((e) => e.dayOfWeek == day.weekday).toList()
      ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
    for (final e in dayEntries) {
      final end = day.add(Duration(minutes: e.endMinute));
      if (!end.isAfter(now)) continue;
      final cancelled = isCancelled(e, day);
      if (next == null) {
        next = (entry: e, day: day, cancelled: cancelled);
        if (!cancelled) break;
      } else if (!cancelled) {
        after = (entry: e, day: day);
        break;
      }
    }
  }

  final result = <String, Object?>{
    'today_rows': jsonEncode(rows),
    'today_extra': todayEntries.length > 5 ? todayEntries.length - 5 : 0,
    'today_label': isAr ? 'حصص اليوم' : "Emploi du jour",
    'next_title': '',
    'next_meta': '',
    'next_start_epoch': 0,
    'next_end_epoch': 0,
    'next_cancelled': false,
    'next_after': '',
    'next_presence': '',
    'next_day': 0,
  };
  if (next != null) {
    final e = next.entry;
    final start = next.day.add(Duration(minutes: e.startMinute));
    final end = next.day.add(Duration(minutes: e.endMinute));
    result['next_title'] = _title(e, isAr);
    result['next_meta'] =
        '${_hhmm(e.startMinute)}–${_hhmm(e.endMinute)} · ${e.roomLabel}'
        '${_prof(e, isAr).isEmpty ? '' : ' · ${_prof(e, isAr)}'}';
    result['next_start_epoch'] = start.millisecondsSinceEpoch;
    result['next_end_epoch'] = end.millisecondsSinceEpoch;
    result['next_cancelled'] = next.cancelled;
    result['next_day'] = e.dayOfWeek;
    result['next_presence'] =
        presenceByOccurrence['${e.id}|${_dateKey(next.day)}'] ?? '';
    if (next.cancelled && after != null) {
      final a = after.entry;
      result['next_after'] = isAr
          ? 'اللي بعدها: ${_title(a, isAr)} ${_hhmm(a.startMinute)}'
          : 'Ensuite : ${_title(a, isAr)} à ${_hhmm(a.startMinute)}';
    }
  }
  return result;
}

/// Pure snapshot builder (unit-tested): nearest upcoming DS/exam.
Map<String, Object?> buildDsSnapshot({
  required List<Exam> exams,
  required bool isAr,
  required DateTime now,
}) {
  Exam? best;
  DateTime? bestStart;
  for (final exam in exams) {
    if (!exam.isActive) continue;
    final date = DateTime.tryParse(exam.date);
    if (date == null) continue;
    final start = DateTime(date.year, date.month, date.day)
        .add(Duration(minutes: exam.startMinute));
    final end = DateTime(date.year, date.month, date.day)
        .add(Duration(minutes: exam.endMinute));
    if (!end.isAfter(now)) continue;
    if (bestStart == null || start.isBefore(bestStart)) {
      best = exam;
      bestStart = start;
    }
  }
  if (best == null || bestStart == null) {
    return {'ds_title': '', 'ds_meta': '', 'ds_epoch': 0, 'ds_room': ''};
  }
  final title = isAr && best.courseTitleAr.isNotEmpty
      ? best.courseTitleAr
      : best.courseTitleFr;
  final d = bestStart;
  final dateLabel =
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} · ${_hhmm(best.startMinute)}';
  return {
    'ds_title': title,
    'ds_meta': dateLabel,
    'ds_epoch': bestStart.millisecondsSinceEpoch,
    'ds_room': best.roomLabel,
  };
}

/// Deep-link route for a widget tap (moncampus://emploi?day=2 ...).
String widgetRoute(Uri? uri) {
  switch (uri?.host) {
    case 'emploi':
      final day = int.tryParse(uri?.queryParameters['day'] ?? '');
      return day != null && day >= 1 && day <= 6
          ? '/timetable?day=$day'
          : '/timetable';
    case 'examens':
      return '/exams';
    case 'focus':
      return '/pomodoro';
    case 'login':
      return '/login';
    default:
      return '/accueil';
  }
}

/// Background action from the Focus widget button: toggle the
/// Pomodoro timer without opening the app. Works on the persisted
/// engine; the main isolate reloads it on resume, and the scheduled
/// end notification is kept in sync here.
@pragma('vm:entry-point')
Future<void> homeWidgetBackgroundCallback(Uri? uri) async {
  if (uri?.host != 'focus-toggle') return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    if (uid == null) return; // logged out: nothing personal to toggle
    final engineKey = UserScope.key('pomodoro_engine', uid);
    final raw =
        prefs.getString(engineKey) ?? prefs.getString('pomodoro_engine');
    final engine = raw == null
        ? PomodoroEngine()
        : PomodoroEngine.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final now = DateTime.now();
    if (engine.running) {
      engine.pause(now);
    } else {
      // A phase that ended while everything was closed counts as
      // done and the next phase waits, like an app relaunch.
      engine.checkTransition(now, autoStartNext: false);
      engine.start(now);
    }
    await prefs.setString(engineKey, jsonEncode(engine.toJson()));
    await prefs.remove('pomodoro_engine');
    await _syncEndNotification(engine);
    final matiere = prefs.getString(UserScope.key('pomodoro_matiere', uid));
    await HomeWidget.saveWidgetData('focus_running', engine.running);
    await HomeWidget.saveWidgetData('focus_phase', engine.phase.name);
    await HomeWidget.saveWidgetData('focus_subject', matiere ?? '');
    await HomeWidget.saveWidgetData('focus_remaining', engine.remainingAt(now));
    await HomeWidget.saveWidgetData(
      'focus_end_epoch',
      engine.running && engine.endTime != null
          ? engine.endTime!.millisecondsSinceEpoch
          : 0,
    );
    await HomeWidget.saveWidgetData('updated_at', now.millisecondsSinceEpoch);
    await HomeWidget.updateWidget(
        qualifiedAndroidName: HomeWidgets.focusProvider);
  } catch (_) {
    // A failed widget toggle must never crash anything.
  }
}

Future<void> _syncEndNotification(PomodoroEngine engine) async {
  try {
    tz_data.initializeTimeZones();
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await plugin.cancel(id: 7101);
    final endTime = engine.endTime;
    if (!engine.running || endTime == null) return;
    final (title, body) = switch (engine.phase) {
      PomodoroPhase.focus => (
          'Session de focus terminée 🎉',
          "Bravo ! Prends une pause, tu l'as méritée.",
        ),
      PomodoroPhase.shortBreak => (
          'Pause terminée',
          'Allez, on repart pour une session de focus 💪',
        ),
      PomodoroPhase.longBreak => (
          'Longue pause terminée',
          'Nouveau cycle, on se concentre 💪',
        ),
    };
    await plugin.zonedSchedule(
      id: 7101,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(endTime, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'pomodoro',
          'Focus (Pomodoro)',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'pomodoro',
    );
  } catch (_) {}
}
