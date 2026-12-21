import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/api_client.dart';
import '../../core/services/user_scope.dart';

import '../auth/auth_provider.dart';

/// One course PDF uploaded by a professor (API: GET /api/cours?courseId=).
class CoursPdf {
  final String id;
  final String courseId;
  final String professorId;
  final String professorName;
  final String title;
  final String fileName;
  final int sizeBytes;
  final int pages;
  final bool textExtracted;
  final String? createdAt;

  /// 'published' | 'draft' (draft = owner professor only).
  final String status;

  /// Destination groups; empty = every group of the course.
  final List<String> groupIds;
  final int viewCount;
  final int downloadCount;

  const CoursPdf({
    required this.id,
    required this.courseId,
    required this.professorId,
    required this.professorName,
    required this.title,
    required this.fileName,
    required this.sizeBytes,
    required this.pages,
    required this.textExtracted,
    this.createdAt,
    this.status = 'published',
    this.groupIds = const [],
    this.viewCount = 0,
    this.downloadCount = 0,
  });

  bool get isDraft => status == 'draft';

  factory CoursPdf.fromJson(Map<String, dynamic> json) => CoursPdf(
        id: json['id'] as String? ?? '',
        courseId: json['courseId'] as String? ?? '',
        professorId: json['professorId'] as String? ?? '',
        professorName: json['professorName'] as String? ?? '',
        title: json['title'] as String? ?? '',
        fileName: json['fileName'] as String? ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        pages: (json['pages'] as num?)?.toInt() ?? 0,
        textExtracted: json['textExtracted'] as bool? ?? false,
        createdAt: json['createdAt'] as String?,
        status: json['status'] == 'draft' ? 'draft' : 'published',
        groupIds: (json['groupIds'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        viewCount: (json['viewCount'] as num?)?.toInt() ?? 0,
        downloadCount: (json['downloadCount'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'courseId': courseId,
        'professorId': professorId,
        'professorName': professorName,
        'title': title,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'pages': pages,
        'textExtracted': textExtracted,
        'createdAt': createdAt,
        'status': status,
        'groupIds': groupIds,
        'viewCount': viewCount,
        'downloadCount': downloadCount,
      };

  String get sizeLabel {
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 0.1) return '${mb.toStringAsFixed(1)} MB';
    return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
  }
}

/// Render's free tier can cold-start for 30-60s, while the generic API
/// timeout is 10s: the first cours open used to fail and Réessayer (by
/// then warm) worked. Cours therefore gets a long timeout and exactly
/// one automatic retry on transient failures.
bool isRetryableCoursError(Object error) =>
    error is TimeoutException ||
    error is SocketException ||
    error is http.ClientException ||
    (error is ApiException && error.statusCode >= 500);

Future<T> retryCoursFetch<T>(
  Future<T> Function() fetch, {
  Duration backoff = const Duration(seconds: 2),
  Future<void> Function(Duration)? wait,
}) async {
  try {
    return await fetch();
  } catch (error) {
    if (!isRetryableCoursError(error)) rethrow;
    await (wait ?? Future.delayed)(backoff);
    return fetch();
  }
}

/// Last successfully loaded list, cached per account + course so the
/// section renders instantly (and offline) while it refreshes.
String coursListCacheKey(String uid, String courseId) =>
    'cached_cours_${uid}_${courseId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}';

String encodeCoursCache(List<CoursPdf> items) =>
    jsonEncode(items.map((e) => e.toJson()).toList());

List<CoursPdf> decodeCoursCache(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(CoursPdf.fromJson)
        .toList();
  } catch (_) {
    return const [];
  }
}

class CoursState {
  final List<CoursPdf> items;
  final bool loading;
  final bool failed;

  /// Ids whose PDF file is saved on this phone (persisted + file-checked).
  final Set<String> downloadedIds;

  /// Id currently downloading (spinner on its card), if any.
  final String? busyId;

  const CoursState({
    this.items = const [],
    this.loading = true,
    this.failed = false,
    this.downloadedIds = const {},
    this.busyId,
  });

  CoursState copyWith({
    List<CoursPdf>? items,
    bool? loading,
    bool? failed,
    Set<String>? downloadedIds,
    String? busyId,
    bool clearBusy = false,
  }) {
    return CoursState(
      items: items ?? this.items,
      loading: loading ?? this.loading,
      failed: failed ?? this.failed,
      downloadedIds: downloadedIds ?? this.downloadedIds,
      busyId: clearBusy ? null : (busyId ?? this.busyId),
    );
  }
}

/// Local storage of course PDFs: app documents / cours / ID.pdf.
/// The downloaded check is persisted in SharedPreferences and always
/// re-verified against the real file, so it survives restarts and
/// stays truthful if the file disappears.
class CoursFiles {
  static const _prefsKey = 'cours_downloaded_ids';

  static Future<String?> _uid() async {
    final prefs = await SharedPreferences.getInstance();
    return UserScope.activeUid(prefs);
  }

  static Future<File> fileFor(String id) async {
    final dir = await getApplicationDocumentsDirectory();
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final uid = await _uid();
    final coursDir = Directory('${dir.path}/cours/${uid ?? 'anon'}');
    if (!await coursDir.exists()) await coursDir.create(recursive: true);
    return File('${coursDir.path}/$safe.pdf');
  }

  static Future<Set<String>> downloadedIds() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    final key = UserScope.key(_prefsKey, uid);
    var ids = (prefs.getStringList(key) ?? const []).toSet();
    if (ids.isEmpty && uid != null) {
      // Migrate legacy downloads to the first signed-in account.
      final legacy = (prefs.getStringList(_prefsKey) ?? const []).toSet();
      if (legacy.isNotEmpty) {
        ids = legacy;
        final dir = await getApplicationDocumentsDirectory();
        for (final id in legacy) {
          final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
          final old = File('${dir.path}/cours/$safe.pdf');
          final dest = await fileFor(id);
          if (await old.exists() && !await dest.exists()) {
            await old.copy(dest.path);
          }
        }
        await prefs.remove(_prefsKey);
      }
    }
    final alive = <String>{};
    for (final id in ids) {
      if (await (await fileFor(id)).exists()) alive.add(id);
    }
    if (alive.length != ids.length) {
      await prefs.setStringList(key, alive.toList());
    }
    return alive;
  }

  static Future<void> markDownloaded(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final key = UserScope.key(_prefsKey, await UserScope.activeUid(prefs));
    final ids = (prefs.getStringList(key) ?? const []).toSet()..add(id);
    await prefs.setStringList(key, ids.toList());
  }

  static Future<void> forget(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final key = UserScope.key(_prefsKey, await UserScope.activeUid(prefs));
    final ids = (prefs.getStringList(key) ?? const []).toSet()..remove(id);
    await prefs.setStringList(key, ids.toList());
    final file = await fileFor(id);
    if (await file.exists()) await file.delete();
  }
}

class CoursNotifier extends StateNotifier<CoursState> {
  final Ref _ref;
  final String courseId;
  int _loadGeneration = 0;

  CoursNotifier(this._ref, this.courseId) : super(const CoursState()) {
    load();
  }

  Future<List<CoursPdf>> _readCache() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    if (uid == null || uid.isEmpty) return const [];
    return decodeCoursCache(prefs.getString(coursListCacheKey(uid, courseId)));
  }

  Future<void> _saveCache(List<CoursPdf> items) async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    if (uid == null || uid.isEmpty) return;
    await prefs.setString(
        coursListCacheKey(uid, courseId), encodeCoursCache(items));
  }

  Future<void> load() async {
    final generation = ++_loadGeneration;
    bool stale() => !mounted || generation != _loadGeneration;
    // Instant display from the per-account cache while refreshing.
    final cached = await _readCache();
    final downloaded = await CoursFiles.downloadedIds();
    if (stale()) return;
    if (cached.isNotEmpty) {
      state = CoursState(
        items: cached,
        loading: false,
        downloadedIds: downloaded,
        busyId: state.busyId,
      );
    } else if (state.items.isEmpty) {
      state = state.copyWith(loading: true, failed: false);
    }
    try {
      final api = _ref.read(apiClientProvider);
      final data = await retryCoursFetch(
        () => api.getJson(
          '/cours?courseId=${Uri.encodeQueryComponent(courseId)}',
          timeout: const Duration(seconds: 35),
        ),
      );
      final raw = data['cours'] as List<dynamic>? ?? const [];
      final items =
          raw.whereType<Map<String, dynamic>>().map(CoursPdf.fromJson).toList();
      await _saveCache(items);
      if (stale()) return;
      state = CoursState(
        items: items,
        loading: false,
        downloadedIds: downloaded,
        busyId: state.busyId,
      );
    } catch (_) {
      if (stale()) return;
      // Cached/existing items carry the screen silently; the friendly
      // error appears only when there is nothing to show, after retry.
      if (state.items.isNotEmpty) {
        state = state.copyWith(loading: false, failed: false);
      } else {
        state = state.copyWith(
          loading: false,
          failed: true,
          downloadedIds: downloaded,
        );
      }
    }
  }

  /// Download the PDF bytes and save them on the phone.
  /// Returns the local file path, or null on failure.
  Future<String?> download(CoursPdf pdf) async {
    final existing = await CoursFiles.fileFor(pdf.id);
    if (await existing.exists()) {
      await CoursFiles.markDownloaded(pdf.id);
      if (mounted) {
        state = state.copyWith(downloadedIds: {...state.downloadedIds, pdf.id});
      }
      return existing.path;
    }
    state = state.copyWith(busyId: pdf.id);
    try {
      final api = _ref.read(apiClientProvider);
      final bytes = await api.getBytes('/cours/${pdf.id}/download');
      await existing.writeAsBytes(bytes, flush: true);
      await CoursFiles.markDownloaded(pdf.id);
      if (mounted) {
        state = state.copyWith(
          downloadedIds: {...state.downloadedIds, pdf.id},
          clearBusy: true,
        );
      }
      return existing.path;
    } catch (_) {
      if (mounted) state = state.copyWith(clearBusy: true);
      return null;
    }
  }

  /// Local path if already on the phone (offline open), else download.
  Future<String?> ensureLocal(CoursPdf pdf) => download(pdf);

  Future<bool> delete(CoursPdf pdf) async {
    try {
      final api = _ref.read(apiClientProvider);
      await api.deleteJson('/cours/${pdf.id}');
      await CoursFiles.forget(pdf.id);
      final remaining = state.items.where((e) => e.id != pdf.id).toList();
      await _saveCache(remaining);
      if (mounted) {
        state = state.copyWith(
          items: remaining,
          downloadedIds: {...state.downloadedIds}..remove(pdf.id),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Professor upload (multipart). [onProgress] receives 0..1.
  Future<bool> upload({
    required String filePath,
    required String fileName,
    required String title,
    String status = 'published',
    List<String> groupIds = const [],
    bool notify = true,
    void Function(double progress)? onProgress,
  }) async {
    try {
      final api = _ref.read(apiClientProvider);
      await api.uploadMultipart(
        '/cours',
        fields: {
          'courseId': courseId,
          'title': title,
          'status': status,
          'groupIds': groupIds.join(','),
          'notify': notify ? 'true' : 'false',
        },
        filePath: filePath,
        fileName: fileName,
        onProgress: onProgress,
      );
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Owner edit: title / status (publish a draft) / destination classes.
  Future<bool> updatePdf(
    CoursPdf pdf, {
    String? title,
    String? status,
    List<String>? groupIds,
    bool notify = true,
  }) async {
    try {
      await _ref.read(apiClientProvider).patchJson('/cours/${pdf.id}', {
        if (title != null) 'title': title,
        if (status != null) 'status': status,
        if (groupIds != null) 'groupIds': groupIds,
        'notify': notify,
      });
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Owner replaces the PDF file (server re-extracts the text).
  Future<bool> replacePdf(
    CoursPdf pdf, {
    required String filePath,
    required String fileName,
    void Function(double progress)? onProgress,
  }) async {
    try {
      await _ref.read(apiClientProvider).uploadMultipart(
            '/cours/${pdf.id}/replace',
            fields: const {},
            filePath: filePath,
            fileName: fileName,
            onProgress: onProgress,
          );
      await CoursFiles.forget(pdf.id);
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort view counter (student opening the PDF).
  Future<void> markViewed(CoursPdf pdf) async {
    try {
      await _ref.read(apiClientProvider).postJson('/cours/${pdf.id}/view', {});
    } catch (_) {}
  }
}

final coursProvider =
    StateNotifierProvider.family<CoursNotifier, CoursState, String>(
  (ref, courseId) => CoursNotifier(ref, courseId),
);
