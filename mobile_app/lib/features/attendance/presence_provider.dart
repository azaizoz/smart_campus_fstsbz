import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/offline_cache.dart';
import '../auth/auth_provider.dart';

/// Point vert présence (student): own attendance summary from
/// `GET /attendance/mine`, cached for offline like the other boxes.
/// Rates count closed sessions only (backend); [sessions] keeps every
/// record so the Emploi dot turns green right after a QR scan.

class PresenceCourse {
  final String courseId;
  final String courseCode;
  final String courseName;
  final String courseNameAr;
  final int present;
  final int absent;
  final int? rate;
  final String? lastDate;
  final String? lastStatus;

  const PresenceCourse({
    required this.courseId,
    required this.courseCode,
    required this.courseName,
    required this.courseNameAr,
    required this.present,
    required this.absent,
    required this.rate,
    required this.lastDate,
    required this.lastStatus,
  });

  factory PresenceCourse.fromJson(Map<String, dynamic> json) {
    final last = json['lastSession'] as Map<String, dynamic>?;
    return PresenceCourse(
      courseId: json['courseId'] as String? ?? '',
      courseCode: json['courseCode'] as String? ?? '',
      courseName: json['courseName'] as String? ?? '',
      courseNameAr: json['courseNameAr'] as String? ?? '',
      present: (json['present'] as num?)?.toInt() ?? 0,
      absent: (json['absent'] as num?)?.toInt() ?? 0,
      rate: (json['rate'] as num?)?.toInt(),
      lastDate: last?['date'] as String?,
      lastStatus: last?['status'] as String?,
    );
  }
}

class PresenceRecent {
  final String date;
  final String courseName;
  final String courseNameAr;
  final String status; // present | absent

  const PresenceRecent({
    required this.date,
    required this.courseName,
    required this.courseNameAr,
    required this.status,
  });

  factory PresenceRecent.fromJson(Map<String, dynamic> json) {
    return PresenceRecent(
      date: json['date'] as String? ?? '',
      courseName: json['courseName'] as String? ?? '',
      courseNameAr: json['courseNameAr'] as String? ?? '',
      status: json['status'] as String? ?? '',
    );
  }
}

class MyPresence {
  final int present;
  final int absent;
  final int? rate;
  final List<PresenceCourse> courses;
  final List<PresenceRecent> recent;

  /// "timetableEntryId|sessionDate" -> present/absent, for Emploi dots.
  final Map<String, String> byOccurrence;

  const MyPresence({
    this.present = 0,
    this.absent = 0,
    this.rate,
    this.courses = const [],
    this.recent = const [],
    this.byOccurrence = const {},
  });

  factory MyPresence.fromJson(Map<String, dynamic> json) {
    final overall = json['overall'] as Map<String, dynamic>? ?? {};
    final byOccurrence = <String, String>{};
    for (final raw in json['sessions'] as List<dynamic>? ?? []) {
      final s = raw as Map<String, dynamic>;
      byOccurrence['${s['timetableEntryId']}|${s['sessionDate']}'] =
          s['status'] as String? ?? '';
    }
    return MyPresence(
      present: (overall['present'] as num?)?.toInt() ?? 0,
      absent: (overall['absent'] as num?)?.toInt() ?? 0,
      rate: (overall['rate'] as num?)?.toInt(),
      courses: (json['courses'] as List<dynamic>? ?? [])
          .map((e) => PresenceCourse.fromJson(e as Map<String, dynamic>))
          .toList(),
      recent: (json['recent'] as List<dynamic>? ?? [])
          .map((e) => PresenceRecent.fromJson(e as Map<String, dynamic>))
          .toList(),
      byOccurrence: byOccurrence,
    );
  }

  bool get isEmpty => present == 0 && absent == 0 && recent.isEmpty;

  String? statusFor(String timetableEntryId, String sessionDate) =>
      byOccurrence['$timetableEntryId|$sessionDate'];
}

class PresenceState {
  final MyPresence presence;
  final bool loading;
  final bool isOfflineFallback;
  final bool hasError;

  const PresenceState({
    this.presence = const MyPresence(),
    this.loading = false,
    this.isOfflineFallback = false,
    this.hasError = false,
  });
}

class PresenceNotifier extends StateNotifier<PresenceState> {
  final Ref _ref;

  PresenceNotifier(this._ref) : super(const PresenceState(loading: true)) {
    loadPresence();
  }

  Future<void> loadPresence() async {
    final profile = _ref.read(authProvider).profile;
    if (profile == null || profile.role != 'student') {
      state = const PresenceState(loading: false);
      return;
    }
    state = PresenceState(presence: state.presence, loading: true);
    final cache = _ref.read(offlineCacheProvider);
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/attendance/mine');
      await cache.savePresence(profile.uid, data);
      state = PresenceState(
        presence: MyPresence.fromJson(data),
        loading: false,
      );
    } catch (_) {
      // Offline: cached payload carries the dots and the Ma présence
      // screen silently (no banner). Error only when nothing is cached.
      final cached = await cache.loadPresence(profile.uid);
      if (cached != null) {
        state = PresenceState(
          presence: MyPresence.fromJson(cached),
          loading: false,
          isOfflineFallback: true,
        );
      } else {
        state = PresenceState(
          presence: state.presence,
          loading: false,
          hasError: state.presence.isEmpty,
        );
      }
    }
  }
}

final presenceProvider = StateNotifierProvider<PresenceNotifier, PresenceState>(
  (ref) => PresenceNotifier(ref),
);
