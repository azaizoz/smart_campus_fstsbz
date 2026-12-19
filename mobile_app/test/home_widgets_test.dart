import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/contracts/models.dart';
import 'package:mon_campus/features/widgets/home_widgets.dart';

TimetableEntry entry({
  required String id,
  required int day,
  required int start,
  required int end,
  String title = 'Algorithmique',
}) =>
    TimetableEntry(
      id: id,
      courseId: 'c-$id',
      courseCode: id.toUpperCase(),
      courseTitleFr: title,
      courseTitleAr: '',
      professorNameFr: 'Samar Bouazizi',
      professorNameAr: '',
      groupId: 'grp-si1-g1',
      roomLabel: 'A12',
      dayOfWeek: day,
      startMinute: start,
      endMinute: end,
      sessionType: 'CM',
    );

void main() {
  // Saturday 2026-12-19 06:30, like the approval morning.
  final now = DateTime(2026, 12, 19, 6, 30);

  test('next course is today upcoming with presence and meta', () {
    final snap = buildTimetableSnapshot(
      entries: [
        entry(id: 'a', day: 6, start: 8 * 60, end: 10 * 60),
        entry(id: 'b', day: 6, start: 10 * 60, end: 12 * 60, title: 'Réseaux'),
      ],
      cancellations: const [],
      presenceByOccurrence: const {'a|2026-12-19': 'present'},
      isAr: false,
      now: now,
    );
    expect(snap['next_title'], 'Algorithmique');
    expect(snap['next_meta'], contains('08:00–10:00'));
    expect(snap['next_meta'], contains('Samar Bouazizi'));
    expect(snap['next_cancelled'], false);
    expect(snap['next_presence'], 'present');
    final rows = jsonDecode(snap['today_rows'] as String) as List;
    expect(rows.length, 2);
    expect(rows.first['state'], 'upcoming');
    expect(snap['today_extra'], 0);
  });

  test('cancelled next course names the following session', () {
    final snap = buildTimetableSnapshot(
      entries: [
        entry(id: 'a', day: 6, start: 8 * 60, end: 10 * 60),
        entry(id: 'b', day: 6, start: 10 * 60, end: 12 * 60, title: 'Réseaux'),
      ],
      cancellations: const [
        ClassCancellation(
          id: 'x',
          timetableEntryId: 'a',
          occurrenceDate: '2026-12-19',
          reason: '',
          courseCode: 'A',
        ),
      ],
      presenceByOccurrence: const {},
      isAr: false,
      now: now,
    );
    expect(snap['next_cancelled'], true);
    expect(snap['next_after'], contains('Réseaux'));
    final rows = jsonDecode(snap['today_rows'] as String) as List;
    expect(rows.first['state'], 'cancelled');
  });

  test('today rows cap at five with extra count, current highlighted', () {
    final entries = [
      for (var i = 0; i < 7; i++)
        entry(id: 'e$i', day: 6, start: 6 * 60 + i * 60, end: 7 * 60 + i * 60),
    ];
    final snap = buildTimetableSnapshot(
      entries: entries,
      cancellations: const [],
      presenceByOccurrence: const {},
      isAr: true,
      now: now,
    );
    final rows = jsonDecode(snap['today_rows'] as String) as List;
    expect(rows.length, 5);
    expect(snap['today_extra'], 2);
    expect(rows.first['state'], 'current');
    expect(snap['today_label'], 'حصص اليوم');
  });

  test('next course rolls to Monday when the week is over', () {
    final snap = buildTimetableSnapshot(
      entries: [entry(id: 'm', day: 1, start: 8 * 60, end: 10 * 60)],
      cancellations: const [],
      presenceByOccurrence: const {},
      isAr: false,
      now: now,
    );
    expect(snap['next_title'], 'Algorithmique');
    expect(snap['next_day'], 1);
  });

  test('ds snapshot picks nearest upcoming and ignores past/inactive', () {
    Exam exam(String id, String date, {bool active = true}) => Exam(
          id: id,
          courseId: 'c',
          courseCode: 'X',
          courseTitleFr: 'DS $id',
          courseTitleAr: '',
          professorId: 'p',
          professorNameFr: '',
          professorNameAr: '',
          groupId: 'g',
          date: date,
          dayOfWeek: 1,
          start: '09:00',
          end: '10:00',
          startMinute: 9 * 60,
          endMinute: 10 * 60,
          roomLabel: 'B3',
          createdBy: null,
          createdAt: null,
          isActive: active,
        );
    final snap = buildDsSnapshot(
      exams: [
        exam('past', '2026-12-18'),
        exam('off', '2026-12-20', active: false),
        exam('near', '2026-12-22'),
        exam('far', '2026-12-29'),
      ],
      isAr: false,
      now: now,
    );
    expect(snap['ds_title'], 'DS near');
    expect(snap['ds_room'], 'B3');
    expect(buildDsSnapshot(exams: const [], isAr: false, now: now)['ds_title'],
        '');
  });

  test('widget routes map to app screens, unknown falls home', () {
    expect(widgetRoute(Uri.parse('moncampus://emploi?day=2')),
        '/timetable?day=2');
    expect(widgetRoute(Uri.parse('moncampus://examens')), '/exams');
    expect(widgetRoute(Uri.parse('moncampus://focus')), '/pomodoro');
    expect(widgetRoute(Uri.parse('moncampus://login')), '/login');
    expect(widgetRoute(null), '/accueil');
  });
}
