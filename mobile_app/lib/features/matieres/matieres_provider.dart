import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/contracts/models.dart';
import '../grades/grades_provider.dart';
import '../timetable/timetable_provider.dart';

/// One subject of the student's group, with its published grades attached.
/// Built from the timetable (full course list) + the grades endpoint —
/// no new backend needed: averages are already computed server-side
/// (TP 20% + DS 30% + Examen 50%, with re-weighting when a component
/// is missing) and the publish flow already notifies the student.
class Matiere {
  final String courseId;
  final String courseCode;
  final String titleFr;
  final String titleAr;
  final String professorFr;
  final String professorAr;
  final List<Grade> grades;

  const Matiere({
    required this.courseId,
    required this.courseCode,
    required this.titleFr,
    required this.titleAr,
    required this.professorFr,
    required this.professorAr,
    required this.grades,
  });

  /// Mean of the per-grade averages (coefficient = 1 fallback:
  /// no coefficient is exposed to the mobile app yet).
  double? get average {
    final avgs =
        grades.where((g) => g.average != null).map((g) => g.average!).toList();
    if (avgs.isEmpty) return null;
    return (avgs.reduce((a, b) => a + b) / avgs.length * 100).round() / 100;
  }

  bool get hasGrades => grades.isNotEmpty;
}

/// 0 = toutes, 1 = avec notes, 2 = sans notes.
final matieresFilterProvider = StateProvider<int>((ref) => 0);

final matieresProvider = Provider<List<Matiere>>((ref) {
  final entries = ref.watch(timetableProvider).entries;
  final grades = ref.watch(gradesProvider).grades;

  final gradesByCourse = <String, List<Grade>>{};
  for (final g in grades) {
    gradesByCourse.putIfAbsent(g.courseId, () => []).add(g);
  }

  final byCourse = <String, Matiere>{};
  for (final e in entries) {
    byCourse.putIfAbsent(
      e.courseId,
      () => Matiere(
        courseId: e.courseId,
        courseCode: e.courseCode,
        titleFr: e.courseTitleFr,
        titleAr: e.courseTitleAr,
        professorFr: e.professorNameFr,
        professorAr: e.professorNameAr,
        grades: gradesByCourse[e.courseId] ?? const [],
      ),
    );
  }
  // Grades whose course has no timetable entry (e.g. no session this week).
  for (final entry in gradesByCourse.entries) {
    if (!byCourse.containsKey(entry.key)) {
      final first = entry.value.first;
      byCourse[entry.key] = Matiere(
        courseId: first.courseId,
        courseCode: first.courseCode,
        titleFr: first.courseTitleFr,
        titleAr: first.courseTitleAr,
        professorFr: '',
        professorAr: '',
        grades: entry.value,
      );
    }
  }

  final list = byCourse.values.toList()
    ..sort(
        (a, b) => a.titleFr.toLowerCase().compareTo(b.titleFr.toLowerCase()));
  return list;
});

/// General average across matières (mean of matière averages).
final matieresGeneralAverageProvider = Provider<double?>((ref) {
  final matieres = ref.watch(matieresProvider);
  final avgs = matieres
      .where((m) => m.average != null)
      .map((m) => m.average!)
      .toList();
  if (avgs.isEmpty) return null;
  return (avgs.reduce((a, b) => a + b) / avgs.length * 100).round() / 100;
});
