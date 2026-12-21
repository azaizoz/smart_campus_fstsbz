import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../contracts/models.dart';

/// Local read cache (SharedPreferences JSON) for the offline mode.
///
/// The app reads from this cache first and refreshes it whenever the
/// backend answers. One key per user (uid) so a logout can wipe exactly
/// that user's cached data. [clearAll] removes every cached box for a uid.
///
/// Note: the conception doc (01-offline-mode) suggested Hive, but the
/// outbox already persists in SharedPreferences and the cached payloads
/// are small (a few MB at most), so a single JSON store keeps the whole
/// offline layer consistent with no extra dependency.
class OfflineCache {
  static String _timetableKey(String uid) => 'cached_timetable_$uid';
  static String _gradesKey(String uid) => 'cached_grades_$uid';
  static String _announcementsKey(String uid) => 'cached_announcements_$uid';
  static String _examsKey(String uid) => 'cached_exams_$uid';
  static String _clubsKey(String uid) => 'cached_clubs_$uid';
  static String _presenceKey(String uid) => 'cached_presence_$uid';
  static String _publicationsKey(String uid) => 'cached_publications_$uid';
  static String _updatedKey(String box, String uid) =>
      'cached_${box}_updated_$uid';

  Future<void> _saveRaw(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  Future<String?> _loadRaw(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  Future<void> _touch(String box, String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _updatedKey(box, uid),
      DateTime.now().toIso8601String(),
    );
  }

  /// When a box was last refreshed from the backend (null = never).
  Future<DateTime?> lastUpdated(String box, String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_updatedKey(box, uid));
    return raw == null ? null : DateTime.tryParse(raw);
  }

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((item) => fromJson(item as Map<String, dynamic>)).toList();
  }

  // -- Timetable -------------------------------------------------------

  Future<void> saveTimetable(String uid, List<TimetableEntry> entries) async {
    final encoded = jsonEncode(entries.map((e) => e.toJson()).toList());
    await _saveRaw(_timetableKey(uid), encoded);
    await _touch('timetable', uid);
  }

  Future<List<TimetableEntry>> loadTimetable(String uid) async {
    final raw = await _loadRaw(_timetableKey(uid));
    return _decodeList(raw, TimetableEntry.fromJson);
  }

  // -- Grades ----------------------------------------------------------

  Future<void> saveGrades(String uid, List<Grade> grades) async {
    final encoded = jsonEncode(grades.map((e) => e.toJson()).toList());
    await _saveRaw(_gradesKey(uid), encoded);
    await _touch('grades', uid);
  }

  Future<List<Grade>> loadGrades(String uid) async {
    final raw = await _loadRaw(_gradesKey(uid));
    return _decodeList(raw, Grade.fromJson);
  }

  // -- Announcements ---------------------------------------------------

  Future<void> saveAnnouncements(
    String uid,
    List<Announcement> items,
  ) async {
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await _saveRaw(_announcementsKey(uid), encoded);
    await _touch('announcements', uid);
  }

  Future<List<Announcement>> loadAnnouncements(String uid) async {
    final raw = await _loadRaw(_announcementsKey(uid));
    return _decodeList(raw, Announcement.fromJson);
  }

  // -- Exams -----------------------------------------------------------

  Future<void> saveExams(String uid, List<Exam> exams) async {
    final encoded = jsonEncode(exams.map((e) => e.toJson()).toList());
    await _saveRaw(_examsKey(uid), encoded);
    await _touch('exams', uid);
  }

  Future<List<Exam>> loadExams(String uid) async {
    final raw = await _loadRaw(_examsKey(uid));
    return _decodeList(raw, Exam.fromJson);
  }

  // -- Clubs -----------------------------------------------------------

  Future<void> saveClubs(String uid, List<Club> clubs) async {
    final encoded = jsonEncode(clubs.map((e) => e.toJson()).toList());
    await _saveRaw(_clubsKey(uid), encoded);
    await _touch('clubs', uid);
  }

  Future<List<Club>> loadClubs(String uid) async {
    final raw = await _loadRaw(_clubsKey(uid));
    return _decodeList(raw, Club.fromJson);
  }

  // -- Presence (point vert) -------------------------------------------
  // The raw GET /attendance/mine payload, so Emploi dots and the
  // Ma présence screen render offline.

  Future<void> savePresence(String uid, Map<String, dynamic> payload) async {
    await _saveRaw(_presenceKey(uid), jsonEncode(payload));
    await _touch('presence', uid);
  }

  Future<Map<String, dynamic>?> loadPresence(String uid) async {
    final raw = await _loadRaw(_presenceKey(uid));
    if (raw == null || raw.isEmpty) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  // -- Club publications (Actualités) ----------------------------------

  Future<void> savePublications(
      String uid, List<ClubPublication> publications) async {
    final encoded = jsonEncode(publications.map((e) => e.toJson()).toList());
    await _saveRaw(_publicationsKey(uid), encoded);
    await _touch('publications', uid);
  }

  Future<List<ClubPublication>> loadPublications(String uid) async {
    final raw = await _loadRaw(_publicationsKey(uid));
    return _decodeList(raw, ClubPublication.fromJson);
  }

  /// Removes every cached box for [uid] (called on logout).
  Future<void> clearAll(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [
      _timetableKey(uid),
      _gradesKey(uid),
      _announcementsKey(uid),
      _examsKey(uid),
      _clubsKey(uid),
      _presenceKey(uid),
      _publicationsKey(uid),
      _updatedKey('timetable', uid),
      _updatedKey('grades', uid),
      _updatedKey('announcements', uid),
      _updatedKey('exams', uid),
      _updatedKey('clubs', uid),
      _updatedKey('presence', uid),
      _updatedKey('publications', uid),
    ]) {
      await prefs.remove(key);
    }
    // Per-course cours lists (cached_cours_<uid>_<courseId>).
    for (final key in prefs.getKeys()) {
      if (key.startsWith('cached_cours_${uid}_')) {
        await prefs.remove(key);
      }
    }
  }
}

/// Shared cache instance used by the feature providers.
final offlineCacheProvider = Provider<OfflineCache>((ref) => OfflineCache());
