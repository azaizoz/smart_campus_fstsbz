import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/contracts/models.dart';
import 'package:mon_campus/features/professor/prof_data.dart';

TimetableEntry entry({int day = 1, int start = 510, int end = 600}) =>
    TimetableEntry(
      id: 'e1',
      courseId: 'c1',
      courseCode: 'ALGO',
      courseTitleFr: 'Algorithmique',
      courseTitleAr: '',
      professorNameFr: 'Prof',
      professorNameAr: '',
      groupId: 'grp-si1-g1',
      roomLabel: 'Info 6',
      dayOfWeek: day,
      startMinute: start,
      endMinute: end,
      sessionType: 'TP',
    );

void main() {
  test('group label is readable without classes data', () {
    expect(profGroupLabel('grp-si1-g1', const []), 'SI1 · G1');
  });

  test('next occurrence rolls to next week after the session ends', () {
    // Monday 2026-12-14 11:00, session Mon 08:30-10:00 already over.
    final date = profNextOccurrence(entry(), DateTime(2026, 12, 14, 11));
    expect(profDateKey(date), '2026-12-21');
  });

  test('next occurrence stays today while running', () {
    final date = profNextOccurrence(entry(), DateTime(2026, 12, 14, 9));
    expect(profDateKey(date), '2026-12-14');
  });

  test('cancellation matches entry + date only', () {
    const cancellations = [
      ClassCancellation(
        id: 'e1_2026-12-14',
        timetableEntryId: 'e1',
        occurrenceDate: '2026-12-14',
        reason: '',
        courseCode: 'ALGO',
      ),
    ];
    expect(
        profIsCancelled(cancellations, 'e1', DateTime(2026, 12, 14)), isTrue);
    expect(
        profIsCancelled(cancellations, 'e1', DateTime(2026, 12, 21)), isFalse);
  });

  test('subjects dedupe groups per course', () {
    final subjects = profSubjects([entry(), entry()]);
    expect(subjects.length, 1);
    expect(subjects.first.groupIds, {'grp-si1-g1'});
  });

  test('sheet counts unmarked separately from absent', () {
    const sheet = ProfSheet(
      timetableEntryId: 'e1',
      sessionDate: '2026-12-14',
      cancelled: false,
      students: [
        ProfSheetStudent(
            uid: 'a',
            studentCode: '',
            fullNameFr: 'A',
            fullNameAr: '',
            status: 'present',
            absenceTotal: 0),
        ProfSheetStudent(
            uid: 'b',
            studentCode: '',
            fullNameFr: 'B',
            fullNameAr: '',
            status: 'unmarked',
            absenceTotal: 3),
      ],
    );
    expect(sheet.present, 1);
    expect(sheet.absent, 0);
    expect(sheet.unmarked, 1);
  });
}
