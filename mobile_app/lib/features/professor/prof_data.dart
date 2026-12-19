import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/contracts/models.dart';
import '../auth/auth_provider.dart';
import '../cours/cours_provider.dart';

/// Professor data layer — deliberately light:
/// - timetable / exams / notifications reuse the existing providers,
/// - classes + own PDFs load lazily, once, only when a professor
///   screen asks (this provider is not watched by student screens),
/// - one GET /cours for every subject instead of one per course.
class ProfClass {
  final String groupId;
  final String groupCode;
  final String groupNameFr;
  final String groupNameAr;
  final String courseId;
  final String courseCode;
  final String courseTitleFr;
  final String courseTitleAr;
  final int studentCount;
  final int? presenceRate;
  final List<ProfClassEntry> entries;
  final ProfClassEntry? nextSession;
  final String? nextSessionDate;

  const ProfClass({
    required this.groupId,
    required this.groupCode,
    required this.groupNameFr,
    required this.groupNameAr,
    required this.courseId,
    required this.courseCode,
    required this.courseTitleFr,
    required this.courseTitleAr,
    required this.studentCount,
    required this.presenceRate,
    required this.entries,
    required this.nextSession,
    required this.nextSessionDate,
  });

  String get key => '${groupId}_$courseId';
  String title(bool isAr) =>
      isAr && courseTitleAr.isNotEmpty ? courseTitleAr : courseTitleFr;
  String groupLabel(bool isAr) => groupCode.isNotEmpty ? groupCode : groupId;

  factory ProfClass.fromJson(Map<String, dynamic> json) {
    final entries = (json['entries'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ProfClassEntry.fromJson)
        .toList();
    final next = json['nextSession'] as Map<String, dynamic>?;
    return ProfClass(
      groupId: json['groupId'] as String? ?? '',
      groupCode: json['groupCode'] as String? ?? '',
      groupNameFr: json['groupNameFr'] as String? ?? '',
      groupNameAr: json['groupNameAr'] as String? ?? '',
      courseId: json['courseId'] as String? ?? '',
      courseCode: json['courseCode'] as String? ?? '',
      courseTitleFr: json['courseTitleFr'] as String? ?? '',
      courseTitleAr: json['courseTitleAr'] as String? ?? '',
      studentCount: (json['studentCount'] as num?)?.toInt() ?? 0,
      presenceRate: (json['presenceRate'] as num?)?.toInt(),
      entries: entries,
      nextSession: next == null ? null : ProfClassEntry.fromJson(next),
      nextSessionDate: next?['date'] as String?,
    );
  }
}

class ProfClassEntry {
  final String timetableEntryId;
  final int dayOfWeek;
  final int startMinute;
  final int endMinute;
  final String roomLabel;
  final String sessionType;

  const ProfClassEntry({
    required this.timetableEntryId,
    required this.dayOfWeek,
    required this.startMinute,
    required this.endMinute,
    required this.roomLabel,
    required this.sessionType,
  });

  factory ProfClassEntry.fromJson(Map<String, dynamic> json) => ProfClassEntry(
        timetableEntryId: json['timetableEntryId'] as String? ?? '',
        dayOfWeek: (json['dayOfWeek'] as num?)?.toInt() ?? 1,
        startMinute: (json['startMinute'] as num?)?.toInt() ?? 0,
        endMinute: (json['endMinute'] as num?)?.toInt() ?? 0,
        roomLabel: json['roomLabel'] as String? ?? '',
        sessionType: json['sessionType'] as String? ?? 'CM',
      );
}

class ProfSheetStudent {
  final String uid;
  final String studentCode;
  final String fullNameFr;
  final String fullNameAr;
  final String status; // present | absent | unmarked
  final int absenceTotal;

  const ProfSheetStudent({
    required this.uid,
    required this.studentCode,
    required this.fullNameFr,
    required this.fullNameAr,
    required this.status,
    required this.absenceTotal,
  });

  String name(bool isAr) =>
      isAr && fullNameAr.isNotEmpty ? fullNameAr : fullNameFr;

  factory ProfSheetStudent.fromJson(Map<String, dynamic> json) =>
      ProfSheetStudent(
        uid: json['uid'] as String? ?? '',
        studentCode: json['studentCode'] as String? ?? '',
        fullNameFr: json['fullNameFr'] as String? ?? '',
        fullNameAr: json['fullNameAr'] as String? ?? '',
        status: json['status'] as String? ?? 'unmarked',
        absenceTotal: (json['absenceTotal'] as num?)?.toInt() ?? 0,
      );

  ProfSheetStudent copyWith({String? status}) => ProfSheetStudent(
        uid: uid,
        studentCode: studentCode,
        fullNameFr: fullNameFr,
        fullNameAr: fullNameAr,
        status: status ?? this.status,
        absenceTotal: absenceTotal,
      );
}

class ProfSheet {
  final String timetableEntryId;
  final String sessionDate;
  final bool cancelled;
  final List<ProfSheetStudent> students;

  const ProfSheet({
    required this.timetableEntryId,
    required this.sessionDate,
    required this.cancelled,
    required this.students,
  });

  int get present => students.where((s) => s.status == 'present').length;
  int get absent => students.where((s) => s.status == 'absent').length;
  int get unmarked => students.where((s) => s.status == 'unmarked').length;

  factory ProfSheet.fromJson(Map<String, dynamic> json) => ProfSheet(
        timetableEntryId: json['timetableEntryId'] as String? ?? '',
        sessionDate: json['sessionDate'] as String? ?? '',
        cancelled: json['cancelled'] == true,
        students: (json['students'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProfSheetStudent.fromJson)
            .toList(),
      );
}

class ProfDataState {
  final List<ProfClass> classes;
  final List<CoursPdf> pdfs;
  final bool loading;
  final bool loaded;
  final bool failed;

  const ProfDataState({
    this.classes = const [],
    this.pdfs = const [],
    this.loading = false,
    this.loaded = false,
    this.failed = false,
  });

  ProfDataState copyWith({
    List<ProfClass>? classes,
    List<CoursPdf>? pdfs,
    bool? loading,
    bool? loaded,
    bool? failed,
  }) =>
      ProfDataState(
        classes: classes ?? this.classes,
        pdfs: pdfs ?? this.pdfs,
        loading: loading ?? this.loading,
        loaded: loaded ?? this.loaded,
        failed: failed ?? this.failed,
      );

  int get publishedCount => pdfs.where((e) => !e.isDraft).length;

  /// Distinct students across his classes (group headcounts, deduped
  /// per group so two subjects with the same group count once).
  int get studentTotal {
    final byGroup = <String, int>{};
    for (final c in classes) {
      byGroup[c.groupId] = c.studentCount;
    }
    return byGroup.values.fold(0, (a, b) => a + b);
  }
}

class ProfDataNotifier extends StateNotifier<ProfDataState> {
  final Ref _ref;
  bool _started = false;

  ProfDataNotifier(this._ref) : super(const ProfDataState());

  /// Lazy: first professor screen calls this; later calls are no-ops
  /// unless [force] (pull-to-refresh / after an upload).
  Future<void> ensureLoaded({bool force = false}) async {
    if (_started && !force) return;
    _started = true;
    final profile = _ref.read(authProvider).profile;
    if (profile?.role != 'professor') return;
    state = state.copyWith(loading: true, failed: false);
    try {
      final api = _ref.read(apiClientProvider);
      // Two calls in parallel, reused by every professor tab.
      final results = await Future.wait([
        api.getJson('/attendance/classes'),
        api.getJson('/cours'),
      ]);
      final classes = (results[0]['classes'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ProfClass.fromJson)
          .toList();
      final pdfs = (results[1]['cours'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CoursPdf.fromJson)
          .where((e) => e.professorId == profile!.uid)
          .toList();
      if (!mounted) return;
      state = ProfDataState(
          classes: classes, pdfs: pdfs, loading: false, loaded: true);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(loading: false, failed: true, loaded: true);
    }
  }

  Future<void> refreshPdfs() => ensureLoaded(force: true);

  Future<ProfSheet?> loadSheet(String entryId, String date) async {
    try {
      final data = await _ref.read(apiClientProvider).getJson(
          '/attendance/sheet?timetableEntryId=${Uri.encodeQueryComponent(entryId)}&date=$date');
      final sheet = data['sheet'] as Map<String, dynamic>?;
      return sheet == null ? null : ProfSheet.fromJson(sheet);
    } catch (_) {
      return null;
    }
  }

  /// Instant mark; returns the fresh sheet from the server (audit kept
  /// server-side), or null on failure so the UI can roll back.
  Future<ProfSheet?> mark(
      String entryId, String date, String studentId, String status) async {
    try {
      final data =
          await _ref.read(apiClientProvider).putJson('/attendance/mark', {
        'timetableEntryId': entryId,
        'sessionDate': date,
        'studentId': studentId,
        'status': status,
      });
      final sheet = data['sheet'] as Map<String, dynamic>?;
      return sheet == null ? null : ProfSheet.fromJson(sheet);
    } catch (_) {
      return null;
    }
  }

  Future<bool> publishAnnouncement({
    required String title,
    required String body,
    required List<String> groupIds,
    required bool isAr,
  }) async {
    try {
      await _ref.read(apiClientProvider).postJson('/announcements', {
        'titleFr': title,
        'titleAr': title,
        'bodyFr': body,
        'bodyAr': body,
        'targetScope': 'group',
        'targetIds': groupIds,
        'published': true,
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}

final profDataProvider = StateNotifierProvider<ProfDataNotifier, ProfDataState>(
  (ref) => ProfDataNotifier(ref),
);

/// Subjects the professor teaches, derived from the already-loaded
/// timetable (no extra request): courseId -> (titleFr, titleAr, groups).
class ProfSubject {
  final String courseId;
  final String titleFr;
  final String titleAr;
  final Set<String> groupIds;
  const ProfSubject(this.courseId, this.titleFr, this.titleAr, this.groupIds);
  String title(bool isAr) => isAr && titleAr.isNotEmpty ? titleAr : titleFr;
}

List<ProfSubject> profSubjects(List<TimetableEntry> entries) {
  final byCourse = <String, ProfSubject>{};
  for (final e in entries) {
    final existing = byCourse[e.courseId];
    if (existing == null) {
      byCourse[e.courseId] = ProfSubject(
          e.courseId, e.courseTitleFr, e.courseTitleAr, {e.groupId});
    } else {
      existing.groupIds.add(e.groupId);
    }
  }
  final list = byCourse.values.toList()
    ..sort((a, b) => a.titleFr.compareTo(b.titleFr));
  return list;
}

/// Group code label from timetable entries is the groupId itself in
/// this app (grp-si1-g1); present it readably: SI1 · G1.
String profGroupLabel(String groupId, List<ProfClass> classes) {
  for (final c in classes) {
    if (c.groupId == groupId && c.groupCode.isNotEmpty) return c.groupCode;
  }
  var label = groupId;
  if (label.startsWith('grp-')) label = label.substring(4);
  return label.toUpperCase().replaceAll('-', ' · ');
}

String profTime(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

String profDateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Monday of the current week (local).
DateTime profWeekMonday(DateTime now) => DateTime(now.year, now.month, now.day)
    .subtract(Duration(days: now.weekday - 1));

bool profIsCancelled(
    List<ClassCancellation> cancellations, String entryId, DateTime date) {
  final key = profDateKey(date);
  return cancellations
      .any((c) => c.timetableEntryId == entryId && c.occurrenceDate == key);
}

ClassCancellation? profCancellation(
    List<ClassCancellation> cancellations, String entryId, DateTime date) {
  final key = profDateKey(date);
  for (final c in cancellations) {
    if (c.timetableEntryId == entryId && c.occurrenceDate == key) return c;
  }
  return null;
}

/// Next occurrence of a weekly entry (today if not finished).
DateTime profNextOccurrence(TimetableEntry e, DateTime now) {
  final monday = profWeekMonday(now);
  var date = monday.add(Duration(days: e.dayOfWeek - 1));
  final end = date.add(Duration(minutes: e.endMinute));
  if (end.isBefore(now)) date = date.add(const Duration(days: 7));
  return date;
}

/// Timetable entries are already professor-scoped by the backend.
List<TimetableEntry> profTodayEntries(List<TimetableEntry> entries) {
  final today = DateTime.now().weekday;
  final list = entries.where((e) => e.dayOfWeek == today).toList()
    ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
  return list;
}

void profEnsureData(WidgetRef ref) {
  // Post-frame so provider creation never happens during build.
  Future.microtask(() => ref.read(profDataProvider.notifier).ensureLoaded());
}
