import '../../core/platform.dart';
import '../../core/responsive.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/user_scope.dart';

import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../exams/exams_provider.dart';
import '../matieres/matieres_provider.dart';
import 'desktop_player.dart';
import 'pomodoro_logic.dart';
import 'pomodoro_provider.dart';
import 'youtube_embed.dart';

part 'desktop_pomodoro.dart';

/// Pomodoro + musique — 3 pages comme la preview validée :
/// 1) Focus · ركّز  2) Musique · الموسيقى  3) Mes stats · تقدّمي
class PomodoroScreen extends ConsumerStatefulWidget {
  const PomodoroScreen({
    super.key,
    this.professorMode = false,
    this.initialPage = 0,
  });

  /// Professor variant: pétrole/brass identity, activity chips instead
  /// of subjects, stats by activity. Same engine, playlists and stats.
  final bool professorMode;

  /// 0 Focus, 1 Musique, 2 Stats (Musique row deep-links here).
  final int initialPage;

  @override
  ConsumerState<PomodoroScreen> createState() => _PomodoroScreenState();
}

class _PomodoroScreenState extends ConsumerState<PomodoroScreen> {
  late int _page = widget.initialPage.clamp(0, 2);
  bool _isDark = false;
  bool get _prof => widget.professorMode;

  // Palette: student identity by default, professor pétrole/brass in
  // professor mode (no crème / rose / lime). Getters keep one code path.
  Color get _colTeal => _prof
      ? (_isDark ? const Color(0xFF8EC9E2) : const Color(0xFF0F4A63))
      : AppColors.teal;
  Color get _colLime => _prof
      ? (_isDark ? const Color(0xFF173327) : const Color(0xFFE0F2E7))
      : AppColors.lime;
  Color get _colPink => _prof
      ? (_isDark ? const Color(0xFF8EC9E2) : const Color(0xFF0F4A63))
      : AppColors.pink;
  Color get _colYellow => _prof
      ? (_isDark ? const Color(0xFF3A2F18) : const Color(0xFFF7ECD4))
      : AppColors.yellow;
  Color get _colCream => _prof
      ? (_isDark ? const Color(0xFFEEF4F7) : const Color(0xFFF4F7F8))
      : AppColors.cream;
  Color get _colInk => _prof
      ? (_isDark ? const Color(0xFFEEF4F7) : const Color(0xFF16232B))
      : AppColors.ink;
  Color get _colMuted => _prof
      ? (_isDark ? const Color(0xFFA7B8C2) : const Color(0xFF5B6D77))
      : AppColors.muted;
  Color get _colDarkSurface =>
      _prof ? const Color(0xFF1A2630) : AppColors.darkSurface;
  Color get _colBorderDark =>
      _prof ? const Color(0xFF2A3C49) : const Color(0xFF3A3542);
  Color get _colBorderLight =>
      _prof ? const Color(0xFFDDE6EB) : const Color(0xFFE8DFC8);
  Color get _colLimeSoft => _prof
      ? (_isDark ? const Color(0xFF173327) : const Color(0xFFE0F2E7))
      : const Color(0xFFE7F6C9);
  Color get _colPinkSoft => _prof
      ? (_isDark ? const Color(0xFF1D3542) : const Color(0xFFE2EEF3))
      : const Color(0xFFF9DCEB);
  Color get _colYellowSoft => _prof
      ? (_isDark ? const Color(0xFF3A2F18) : const Color(0xFFF7ECD4))
      : const Color(0xFFFFEFC2);
  Color get _colBlueSoft => _prof
      ? (_isDark ? const Color(0xFF1D3542) : const Color(0xFFE2EEF3))
      : const Color(0xFFD9EAF5);
  Color get _colTrack => _prof
      ? (_isDark ? const Color(0xFF2A3C49) : const Color(0xFFDDE6EB))
      : const Color(0xFFEDE4CC);
  Color get _colPanelAlt => _prof
      ? (_isDark ? const Color(0xFF212F3A) : const Color(0xFFEEF3F5))
      : const Color(0xFFF3EAD2);
  Color get _colBgDark =>
      _prof ? const Color(0xFF10181F) : const Color(0xFF16141A);
  Color get _colPlayer => _prof
      ? (_isDark ? const Color(0xFF0E2230) : const Color(0xFF0F4A63))
      : const Color(0xFF0E0D12);
  Color get _colAmber => _prof
      ? (_isDark ? const Color(0xFFE3B45E) : const Color(0xFFA8741A))
      : const Color(0xFFF59E0B);
  Color get _colTealDark =>
      _prof ? const Color(0xFF1D3542) : const Color(0xFF14506E);
  int _musicTab = 0; // 0 téléphone, 1 YouTube, 2 ambiance
  String _search = '';

  // Music-list scroll positions, restored per account + tab so
  // leaving and reopening Musique lands where the student was.
  final ScrollController _localScroll = ScrollController();
  final ScrollController _ytScroll = ScrollController();
  String? _scrollUid;
  Timer? _scrollSaveTimer;
  static const _kMusicScroll = 'pomodoro_music_scroll_v1';

  void _restoreMusicScroll() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    _scrollUid = uid;
    for (final (tab, controller) in [(0, _localScroll), (1, _ytScroll)]) {
      final saved = sanitizeMusicScrollOffset(
          prefs.getDouble('${UserScope.key(_kMusicScroll, uid)}_$tab'));
      if (saved > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (controller.hasClients) {
            controller
                .jumpTo(saved.clamp(0, controller.position.maxScrollExtent));
          }
        });
      }
    }
  }

  void _saveMusicScroll(int tab, ScrollController controller) {
    if (!controller.hasClients) return;
    final offset = sanitizeMusicScrollOffset(controller.offset);
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(const Duration(milliseconds: 350), () async {
      final prefs = await SharedPreferences.getInstance();
      final uid = _scrollUid ?? await UserScope.activeUid(prefs);
      await prefs.setDouble(
          '${UserScope.key(_kMusicScroll, uid)}_$tab', offset);
    });
  }

  // Desktop-only UI state (see desktop_pomodoro.dart).
  final TextEditingController _taskController = TextEditingController();
  String _tableSort = 'playlist'; // playlist|title|artist|album|duration
  bool _tableSortAsc = true;

  void _pauseOfficialYoutubeIfHidden() {
    if (useOfficialYouTubePlayer && !(_page == 1 && _musicTab == 1)) {
      YoutubeEmbedSession.instance.pause();
    }
  }

  /// Back arrow: pop when Focus was pushed (Accueil/Plus/bubble
  /// push), otherwise land on Accueil. The bubble used to open
  /// Focus with router.go(), which replaced the whole stack, so
  /// maybePop() had nothing to pop and the arrow did nothing.
  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/accueil');
    }
  }

  void _setPage(int page) {
    setState(() => _page = page);
    _pauseOfficialYoutubeIfHidden();
  }

  void _setMusicTab(int tab) {
    setState(() => _musicTab = tab);
    _pauseOfficialYoutubeIfHidden();
  }

  void _setSearch(String value) => setState(() => _search = value);
  void _setYtSearch(String value) => setState(() {
        _ytSearch = value;
        _ytShowResults = false;
      });
  void _setTableSort(String key, {bool resetDirection = false}) {
    setState(() {
      if (resetDirection || _tableSort != key) {
        _tableSort = key;
        _tableSortAsc = true;
      } else {
        _tableSortAsc = !_tableSortAsc;
      }
    });
  }

  String _ytSearch = '';
  final TextEditingController _ytLinkController = TextEditingController();
  String _ytLinkError = '';
  bool _ytLinkBusy = false;
  List<YoutubeSearchResult> _ytResults = const [];
  bool _ytSearching = false;
  String? _ytSearchError;
  bool _ytShowResults = false;

  /// The student's own YouTube list, persisted locally. Seeded with
  /// [defaultYtVideos] on first run only.
  List<YtVideo> _ytVideos = defaultYtVideos;
  static const _kYtVideos = 'pomodoro_youtube_videos_v1';
  static const _kYtDirty = 'pomodoro_youtube_videos_dirty_v1';
  static const _kYtBase = 'pomodoro_youtube_videos_base_v1';
  Timer? _ytSyncTimer;
  bool _ytSyncing = false;
  bool _ytSyncPending = false;
  bool _ytLocalFreshSeed = false;
  String? _ytUid;

  @override
  void initState() {
    super.initState();
    _loadYtVideos();
    _localScroll.addListener(() => _saveMusicScroll(0, _localScroll));
    _ytScroll.addListener(() => _saveMusicScroll(1, _ytScroll));
    _restoreMusicScroll();
    if (widget.professorMode) _profMusicDefault();
  }

  Future<void> _profMusicDefault() async {
    final prefs = await SharedPreferences.getInstance();
    final flag = UserScope.key(
        'prof_music_with_timer_default', await UserScope.activeUid(prefs));
    if (prefs.getBool(flag) == true) return;
    await prefs.setBool(flag, true);
    if (mounted && !ref.read(pomodoroProvider).musicWithTimer) {
      ref.read(pomodoroProvider.notifier).setMusicWithTimer(true);
    }
  }

  Future<void> _loadYtVideos() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    final saved =
        decodeYtVideos(await UserScope.readMigrating(prefs, _kYtVideos, uid));
    final local = saved ?? defaultYtVideos;
    _ytUid = uid;
    _ytLocalFreshSeed = saved == null;
    if (saved == null) {
      await prefs.setString(
          UserScope.key(_kYtVideos, uid), encodeYtVideos(local));
    }
    if (mounted) setState(() => _ytVideos = local);
    await _syncYtWithAccount(uid: uid, local: local);
  }

  /// The list lives on the account: server wins when it exists,
  /// otherwise the local list is uploaded once (migration). Offline
  /// edits (dirty flag) win and upload on the next sync. Failures
  /// are silent — local keeps working, retry on next open/save.
  Future<void> _syncYtWithAccount(
      {required String? uid, required List<YtVideo> local}) async {
    if (uid == null || uid.isEmpty) return;
    if (_ytSyncing) {
      // A save during an in-flight sync must not be dropped:
      // rerun once with the latest list when it finishes.
      _ytSyncPending = true;
      return;
    }
    _ytSyncing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final dirty = prefs.getBool(UserScope.key(_kYtDirty, uid)) ?? false;
      final baseRaw = prefs.getString(UserScope.key(_kYtBase, uid));
      Set<String>? baseIds;
      if (baseRaw != null) {
        try {
          baseIds = (jsonDecode(baseRaw) as List).whereType<String>().toSet();
        } catch (_) {
          baseIds = null;
        }
      }
      final api = ref.read(apiClientProvider);
      final payload = await api.getJson('/me/youtube-list');
      final server = parseServerYtVideos(payload);
      final action = decideYtSync(serverExists: server != null, dirty: dirty);
      Future<void> store(List<YtVideo> videos) async {
        await prefs.setString(
            UserScope.key(_kYtVideos, uid), encodeYtVideos(videos));
        await prefs.setString(UserScope.key(_kYtBase, uid),
            jsonEncode(videos.map((v) => v.id).toList()));
        await prefs.setBool(UserScope.key(_kYtDirty, uid), false);
        _ytVideos = videos;
        if (mounted) setState(() {});
      }

      if (action == YtSyncAction.useServer) {
        await store(server!);
      } else if (server != null && dirty && !_ytLocalFreshSeed) {
        // Three-way merge: intentional deletions (in base, gone
        // locally) stay deleted; server additions are kept.
        final merged = mergeYtVideos(server, local, baseIds: baseIds);
        await api.putJson('/me/youtube-list',
            {'videos': merged.map((v) => v.toJson()).toList()});
        await store(merged);
      } else if (server != null && _ytLocalFreshSeed) {
        // Fresh install seed must never overwrite the account list.
        await store(server);
      } else {
        await api.putJson('/me/youtube-list',
            {'videos': local.map((v) => v.toJson()).toList()});
        await store(local);
      }
      _ytLocalFreshSeed = false;
    } catch (_) {
      // Offline or server down: keep local, retry later silently.
    } finally {
      _ytSyncing = false;
      if (_ytSyncPending) {
        _ytSyncPending = false;
        unawaited(_syncYtWithAccount(uid: _ytUid, local: _ytVideos));
      }
    }
  }

  Future<void> _saveYtVideos(List<YtVideo> videos) async {
    setState(() => _ytVideos = videos);
    final prefs = await SharedPreferences.getInstance();
    final uid = await UserScope.activeUid(prefs);
    await prefs.setString(
        UserScope.key(_kYtVideos, uid), encodeYtVideos(videos));
    await prefs.setBool(UserScope.key(_kYtDirty, uid), true);
    _ytUid = uid;
    _ytLocalFreshSeed = false;
    // Sync immediately: a debounce lost additions when the app was
    // closed/uninstalled right after adding.
    _ytSyncTimer?.cancel();
    unawaited(_syncYtWithAccount(uid: uid, local: videos));
  }

  @override
  void dispose() {
    _scrollSaveTimer?.cancel();
    _localScroll.dispose();
    _ytScroll.dispose();
    _taskController.dispose();
    _ytSyncTimer?.cancel();
    // Flush any pending list sync before leaving the screen.
    unawaited(_syncYtWithAccount(uid: _ytUid, local: _ytVideos));
    super.dispose();
  }

  void _ytSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addYtVideoDialog(bool isAr) async {
    final linkController = TextEditingController();
    final titleController = TextEditingController();
    var error = '';
    var busy = false;
    final added = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isAr ? 'زيد فيديو لقائمتك' : 'Ajouter à ta liste'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: linkController,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: isAr ? 'رابط YouTube' : 'Lien YouTube',
                  hintText: 'https://youtu.be/…',
                ),
              ),
              SizedBox(height: 12),
              TextField(
                controller: titleController,
                decoration: InputDecoration(
                  labelText: isAr
                      ? 'عنوان من عندك (اختياري)'
                      : 'Titre perso (optionnel)',
                  hintText: isAr
                      ? 'كان خليتو فارغ نجيبو عنوان الفيديو'
                      : 'Vide = titre YouTube automatique',
                ),
              ),
              if (error.isNotEmpty) ...[
                SizedBox(height: 12),
                Text(error, style: TextStyle(color: _colPink, fontSize: 13.5)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed:
                  busy ? null : () => Navigator.of(dialogContext).pop(false),
              child: Text(isAr ? 'إلغاء' : 'Annuler'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final id = parseYouTubeVideoId(linkController.text);
                      if (id == null) {
                        setDialogState(() => error = isAr
                            ? 'الرابط هذا ما هوش رابط فيديو YouTube صحيح. انسخ رابط الفيديو وعاود.'
                            : "Ce lien n'est pas un lien vidéo YouTube valide. Copie le lien de la vidéo et réessaie.");
                        return;
                      }
                      if (_ytVideos.any((v) => v.id == id)) {
                        setDialogState(() => error = isAr
                            ? 'الفيديو هذا موجود ديجا في قائمتك.'
                            : 'Cette vidéo est déjà dans ta liste.');
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        error = '';
                      });
                      Map<String, dynamic>? oembed;
                      try {
                        final uri = Uri.https('www.youtube.com', '/oembed', {
                          'url': 'https://www.youtube.com/watch?v=$id',
                          'format': 'json',
                        });
                        final res = await http
                            .get(uri)
                            .timeout(const Duration(seconds: 8));
                        if (res.statusCode == 200) {
                          oembed =
                              jsonDecode(res.body) as Map<String, dynamic>?;
                        }
                      } catch (_) {
                        oembed = null; // manual/fallback title below
                      }
                      final video = ytVideoFromOEmbed(id, oembed,
                          manualTitle: titleController.text);
                      final next = addYtVideo(_ytVideos, video);
                      if (next != null) await _saveYtVideos(next);
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(next != null);
                      }
                    },
              child: Text(busy
                  ? (isAr ? 'نزيد…' : 'Ajout…')
                  : (isAr ? 'زيدها' : 'Ajouter')),
            ),
          ],
        ),
      ),
    );
    if (added == true) {
      _ytSnack(isAr ? 'تزادت الفيديو لقائمتك.' : 'Vidéo ajoutée à ta liste.');
    }
  }

  Future<void> _editYtVideoDialog(bool isAr, YtVideo video) async {
    final titleController = TextEditingController(text: video.title(isAr));
    final channelController = TextEditingController(text: video.channel);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'عدّل الفيديو' : 'Modifier la vidéo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              autofocus: true,
              decoration:
                  InputDecoration(labelText: isAr ? 'العنوان' : 'Titre'),
            ),
            SizedBox(height: 12),
            TextField(
              controller: channelController,
              decoration:
                  InputDecoration(labelText: isAr ? 'القناة' : 'Chaîne'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (titleController.text.trim().isEmpty) return;
              Navigator.of(dialogContext).pop(true);
            },
            child: Text(isAr ? 'سجّل' : 'Enregistrer'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await _saveYtVideos(editYtVideo(_ytVideos, video.id,
          titleController.text.trim(), channelController.text.trim()));
    }
  }

  Future<void> _deleteYtVideoDialog(bool isAr, YtVideo video) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'نحّي الفيديو؟' : 'Retirer la vidéo ?'),
        content: Text(isAr
            ? '«${video.title(isAr)}» تتنحى من قائمتك. تنجم تعاود تزيدها برابطها وقت ما تحب.'
            : '« ${video.title(isAr)} » sera retirée de ta liste. Tu pourras la rajouter avec son lien.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _colPink),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'نحّيها' : 'Retirer'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _saveYtVideos(removeYtVideo(_ytVideos, video.id));
    }
  }

  Future<void> _restoreYtDefaultsDialog(bool isAr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
            isAr ? 'رجّع القائمة الأصلية؟' : "Restaurer la liste d'origine ?"),
        content: Text(isAr
            ? 'قائمتك الحالية تتعوّض بقائمة التركيز الأصلية.'
            : "Ta liste actuelle sera remplacée par la liste focus d'origine."),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'رجّعها' : 'Restaurer'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _saveYtVideos(defaultYtVideos);
      _ytSnack(isAr ? 'رجعت القائمة الأصلية.' : "Liste d'origine restaurée.");
    }
  }

  String _fmt(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _fmtDuration(Duration d) => _fmt(d.inSeconds);

  String _fmtMinutes(int minutes, bool isAr) {
    if (minutes < 60) return isAr ? '$minutes دقيقة' : '$minutes min';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (isAr) {
      final hours = h == 1
          ? 'ساعة'
          : h == 2
              ? 'ساعتين'
              : '$h سوايع';
      return m == 0 ? hours : '$hours و$m دقيقة';
    }
    return m == 0 ? '${h}h' : '${h}h ${m.toString().padLeft(2, '0')}';
  }

  Future<void> _customPreset(bool isAr, PomodoroState state) async {
    var focus = state.config.focusMinutes.clamp(5, 90);
    var breakMinutes = state.config.breakMinutes.clamp(1, 30);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isAr ? 'مدّة مخصّصة' : 'Durées personnalisées'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isAr ? 'تركيز: $focus دقيقة' : 'Focus : $focus min'),
              Slider(
                value: focus.toDouble(),
                min: 5,
                max: 90,
                divisions: 17,
                label: '$focus',
                onChanged: (v) => setDialogState(() => focus = v.round()),
              ),
              Text(isAr
                  ? 'Pause: $breakMinutes دقيقة'
                  : 'Pause : $breakMinutes min'),
              Slider(
                value: breakMinutes.toDouble(),
                min: 1,
                max: 30,
                divisions: 29,
                label: '$breakMinutes',
                onChanged: (v) =>
                    setDialogState(() => breakMinutes = v.round()),
              ),
              Text(
                isAr
                    ? 'الـ pause الطويلة بعد 4 جلسات: 15 دقيقة.'
                    : 'Longue pause après 4 sessions : 15 min.',
                style: TextStyle(color: _colMuted, fontSize: 13),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(isAr ? 'إلغاء' : 'Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(isAr ? 'طبّق' : 'Appliquer'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await ref
          .read(pomodoroProvider.notifier)
          .applyConfig(PomodoroConfig.fromMinutes(focus, breakMinutes));
    }
  }

  Future<void> _customMatiere(bool isAr) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'مادّة أخرى' : 'Autre matière'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: isAr ? 'اسم المادّة…' : 'Nom de la matière…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(isAr ? 'حطّها' : 'Choisir'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      ref.read(pomodoroProvider.notifier).setMatiere(name);
    }
  }

  /// Plays one entry of the student's YouTube list: the whole list
  /// becomes the queue (next/previous/shuffle/repeat, background
  /// playback through the media session, Pomodoro toggle included).
  void _playYtVideo(bool isAr, YtVideo video) {
    if (useOfficialYouTubePlayer) {
      // Local music never plays over the official player.
      final state = ref.read(pomodoroProvider);
      if (state.musicPlaying) {
        ref.read(pomodoroProvider.notifier).toggleMusic();
      }
      YoutubeEmbedSession.instance
          .load(video.id, videoTitle: video.title(isAr));
      return;
    }
    final tracks = _ytVideos.map((v) => ytVideoToTrack(v, isAr: isAr)).toList();
    final index = _ytVideos.indexWhere((v) => v.id == video.id);
    ref
        .read(pomodoroProvider.notifier)
        .playYouTubeQueue(tracks, index < 0 ? 0 : index);
  }

  void _playYtResult(YoutubeSearchResult result) {
    final tracks = _ytResults.map((r) => r.toTrack()).toList();
    final index = _ytResults.indexWhere((r) => r.id == result.id);
    ref
        .read(pomodoroProvider.notifier)
        .playYouTubeQueue(tracks, index < 0 ? 0 : index);
  }

  /// Official-player add-by-link (preview: link only, no search).
  /// Valid link is prepended to the saved list, selected and
  /// played in the official player.
  Future<void> _addYtLinkOfficial(bool isAr) async {
    final id = parseYouTubeVideoId(_ytLinkController.text);
    if (id == null) {
      setState(() => _ytLinkError = isAr
          ? 'حط رابط YouTube صحيح، مثال: youtube.com/watch?v=…'
          : 'Mets un lien YouTube valide, ex. youtube.com/watch?v=…');
      return;
    }
    final existing = _ytVideos.where((v) => v.id == id).firstOrNull;
    if (existing != null) {
      setState(() => _ytLinkError = '');
      _ytLinkController.clear();
      _playYtVideo(isAr, existing);
      _ytSnack(isAr ? 'الفيديو هذا موجود في قائمتك.' : 'Déjà dans ta liste.');
      return;
    }
    setState(() {
      _ytLinkBusy = true;
      _ytLinkError = '';
    });
    Map<String, dynamic>? oembed;
    try {
      final uri = Uri.https('www.youtube.com', '/oembed', {
        'url': 'https://www.youtube.com/watch?v=$id',
        'format': 'json',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        oembed = jsonDecode(res.body) as Map<String, dynamic>?;
      }
    } catch (_) {
      oembed = null;
    }
    final video = ytVideoFromOEmbed(id, oembed);
    await _saveYtVideos([video, ..._ytVideos]);
    if (!mounted) return;
    setState(() => _ytLinkBusy = false);
    _ytLinkController.clear();
    _playYtVideo(isAr, video);
  }

  Future<void> _addYtResult(bool isAr, YoutubeSearchResult result) async {
    final next = addYtVideo(_ytVideos, result.toYtVideo());
    if (next == null) {
      _ytSnack(isAr ? 'الفيديو هذا موجود في قائمتك.' : 'Déjà dans ta liste.');
      return;
    }
    await _saveYtVideos(next);
    _ytSnack(isAr ? 'تزادت الفيديو لقائمتك.' : 'Vidéo ajoutée à ta liste.');
  }

  Future<void> _runYouTubeSearch(bool isAr) async {
    final query = _ytSearch.trim();
    if (query.isEmpty) return;
    setState(() {
      _ytSearching = true;
      _ytSearchError = null;
      _ytShowResults = true;
    });
    try {
      final results =
          await ref.read(pomodoroProvider.notifier).searchYouTube(query);
      if (!mounted) return;
      setState(() {
        _ytResults = results;
        _ytSearching = false;
      });
    } on YoutubeAudioException catch (e) {
      if (!mounted) return;
      setState(() {
        _ytSearching = false;
        _ytSearchError = youtubeAudioErrorMessage(e.kind, isAr: isAr);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ytSearching = false;
        _ytSearchError = youtubeAudioErrorMessage(
            YoutubeAudioError.extractionFailed,
            isAr: isAr);
      });
    }
  }

  void _submitYouTubeSearch(bool isAr) {
    final id = parseYouTubeVideoId(_ytSearch);
    if (id != null) {
      final video = YtVideo(
        id: id,
        titleAr: 'فيديو من رابطك',
        titleFr: 'Vidéo de ton lien',
      );
      ref
          .read(pomodoroProvider.notifier)
          .playYouTubeQueue([ytVideoToTrack(video, isAr: isAr)], 0);
      return;
    }
    _runYouTubeSearch(isAr);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final state = ref.watch(pomodoroProvider);
    final notifier = ref.read(pomodoroProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _isDark = isDark;

    ref.listen(pomodoroProvider.select((s) => s.message), (_, message) {
      if (message != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        notifier.clearMessage();
      }
    });

    final titles = [
      (
        'Focus · ركّز',
        _prof
            ? (isAr
                ? 'تحضير، تصحيح، بحث — Pomodoro'
                : 'Préparation, correction, recherche')
            : (isAr
                ? 'جلسة مراجعة – Pomodoro'
                : 'Session de révision – Pomodoro')
      ),
      (
        'Musique · الموسيقى',
        isAr ? 'شنوة تسمع وانت تراجع؟' : 'Qu\'écoutes-tu en révisant ?'
      ),
      (
        'Mes stats · تقدّمي',
        isAr ? 'شحال ركّزت ما تكذبش عليك' : 'Ton focus, sans te mentir'
      ),
    ];

    // Desktop (>= 1100px window, desktop platforms only): true
    // multi-column Focus/Musique + the fixed player bar pinned
    // under the page. Android and narrow windows keep the exact
    // mobile layout below.
    if (isDesktopPlayerWidth(context)) {
      return Scaffold(
        backgroundColor: isDark ? _colBgDark : _colCream,
        body: DesktopPlayerShell(
          currentPath: '/pomodoro',
          child: Column(
            children: [
              _desktopTopBar(isAr, isDark, titles[_page].$1),
              Expanded(
                child: IndexedStack(
                  index: _page,
                  children: [
                    _desktopFocusPage(isAr, isDark, state),
                    _desktopMusicPage(isAr, isDark, state),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1100),
                        child: _statsPage(isAr, isDark, state),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? _colBgDark : _colCream,
      body: Column(
        children: [
          _header(isAr, isDark, titles[_page].$1, titles[_page].$2),
          Expanded(
            child: IndexedStack(
              index: _page,
              children: [
                // Timer/stats read best in a centred column even on
                // wide windows; Musique uses the full width.
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: _focusPage(isAr, isDark, state),
                  ),
                ),
                _musicPage(isAr, isDark, state),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: _statsPage(isAr, isDark, state),
                  ),
                ),
              ],
            ),
          ),
          _bottomNav(isAr, isDark),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- header
  Widget _header(bool isAr, bool isDark, String title, String subtitle) {
    return Container(
      decoration: BoxDecoration(
        color: _colTeal,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              8, _page == 1 ? 4 : 8, 8, _page == 1 ? 6 : 16),
          child: Row(
            children: [
              IconButton(
                onPressed: _goBack,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: Icon(Icons.arrow_back,
                    color: Colors.white, size: _page == 1 ? 21 : 24),
                tooltip: isAr ? 'رجوع' : 'Retour',
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(title,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: _page == 1 ? 16 : 19,
                            fontWeight: FontWeight.bold)),
                    SizedBox(height: 2),
                    Text(subtitle,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: _page == 1 ? 11.5 : 12.5)),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => _setPage(_page == 2 ? 0 : 2),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: Icon(_page == 2 ? Icons.timer_outlined : Icons.bar_chart,
                    color: Colors.white, size: _page == 1 ? 21 : 24),
                tooltip: _page == 2 ? 'Focus' : (isAr ? 'تقدّمي' : 'Mes stats'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomNav(bool isAr, bool isDark) {
    final items = <(IconData, String)>[
      (Icons.timer_outlined, isAr ? 'ركّز' : 'Focus'),
      (Icons.music_note_outlined, isAr ? 'الموسيقى' : 'Musique'),
      (Icons.bar_chart, isAr ? 'تقدّمي' : 'Stats'),
    ];
    return Container(
      decoration: BoxDecoration(
        color: isDark ? _colDarkSurface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
            top: BorderSide(color: isDark ? _colBorderDark : _colBorderLight)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: 16, vertical: _page == 1 ? 3 : 8),
          child: Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _setPage(i),
                    child: Container(
                      padding:
                          EdgeInsets.symmetric(vertical: _page == 1 ? 3 : 8),
                      decoration: BoxDecoration(
                        color: _page == i
                            ? (isDark ? _colLime : _colLimeSoft)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(items[i].$1,
                              size: _page == 1 ? 19 : 24,
                              color: _page == i
                                  ? (isDark ? _colInk : _colTeal)
                                  : _colMuted),
                          SizedBox(height: 1),
                          Text(items[i].$2,
                              style: TextStyle(
                                  fontSize: _page == 1 ? 11.5 : 12.5,
                                  fontWeight: _page == i
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: _page == i
                                      ? (isDark ? _colInk : _colTeal)
                                      : _colMuted)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- helpers
  Color _card(bool isDark) => isDark ? _colDarkSurface : Colors.white;
  Color _border(bool isDark) => isDark ? _colBorderDark : _colBorderLight;
  Color _text(bool isDark) => isDark ? _colCream : _colInk;

  BoxDecoration _cardDeco(bool isDark, {double radius = 20}) => BoxDecoration(
        color: _card(isDark),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: _border(isDark)),
      );

  // ---------------------------------------------------------------- page 1
  Widget _focusPage(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    // Professor mode never loads student subjects (light + separate).
    final matieres = _prof ? const <Matiere>[] : ref.watch(matieresProvider);
    final isFocus = state.phase == PomodoroPhase.focus;
    final ringColor = switch (state.phase) {
      PomodoroPhase.focus => _colTeal,
      PomodoroPhase.shortBreak => _colLime,
      PomodoroPhase.longBreak => _colYellow,
    };
    final phaseLabel = switch (state.phase) {
      PomodoroPhase.focus => 'Focus · ركّز',
      PomodoroPhase.shortBreak => 'Pause · راحة',
      PomodoroPhase.longBreak => isAr ? 'Pause طويلة' : 'Longue pause',
    };
    final remainingFraction = state.totalSeconds <= 0
        ? 0.0
        : (state.remainingSeconds / state.totalSeconds).clamp(0.0, 1.0);

    Widget durationChip(String label, bool selected, VoidCallback onTap) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: selected ? _colLime : _card(isDark),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? _colLime : _border(isDark)),
            ),
            child: Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: selected ? _colInk : _text(isDark))),
          ),
        ),
      );
    }

    final startLabel = state.running
        ? (isAr ? 'وقّف' : 'Pause')
        : isFocus
            ? (state.remainingSeconds < state.totalSeconds
                ? (isAr ? 'كمّل' : 'Reprendre')
                : (isAr ? 'ابدا' : 'Commencer'))
            : (isAr ? 'ابدا الراحة' : 'Commencer la pause');

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        Text(
            _prof
                ? (isAr ? 'شنوة باش تعمل؟' : 'Quelle activité ?')
                : (isAr ? 'شنوة باش تراجع؟' : 'Que vas-tu réviser ?'),
            style: TextStyle(
                color: _colMuted, fontWeight: FontWeight.bold, fontSize: 14)),
        SizedBox(height: 8),
        if (_prof) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final activity in [
                isAr ? 'تحضير درس' : 'Préparation de cours',
                isAr ? 'تصحيح' : 'Correction',
                isAr ? 'بحث' : 'Recherche',
                isAr ? 'قراءة' : 'Lecture',
              ])
                InkWell(
                  onTap: () => notifier
                      .setMatiere(state.matiere == activity ? null : activity),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: state.matiere == activity
                          ? _colBlueSoft
                          : _card(isDark),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                          color: state.matiere == activity
                              ? _colTeal
                              : _border(isDark)),
                    ),
                    child: Text(activity,
                        style: TextStyle(
                            color: state.matiere == activity
                                ? _colTeal
                                : _colMuted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        ] else
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _pickMatiere(isAr, isDark, state, matieres),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: _cardDeco(isDark, radius: 18),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _colYellow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.menu_book_outlined,
                        color: _colInk, size: 20),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      state.matiere ??
                          (isAr ? 'اختار مادّة' : 'Choisir une matière'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: _text(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 16),
                    ),
                  ),
                  Icon(Icons.keyboard_arrow_down, color: _colMuted),
                ],
              ),
            ),
          ),
        SizedBox(height: 14),
        Row(
          children: [
            durationChip(
                '25 / 5',
                state.config.focusMinutes == 25 &&
                    state.config.breakMinutes == 5,
                () => notifier.applyConfig(PomodoroConfig.fromMinutes(25, 5))),
            SizedBox(width: 10),
            durationChip(
                '50 / 10',
                state.config.focusMinutes == 50 &&
                    state.config.breakMinutes == 10,
                () => notifier.applyConfig(PomodoroConfig.fromMinutes(50, 10))),
            SizedBox(width: 10),
            durationChip(
                isAr ? 'مخصّص' : 'Perso',
                !(state.config.focusMinutes == 25 &&
                        state.config.breakMinutes == 5) &&
                    !(state.config.focusMinutes == 50 &&
                        state.config.breakMinutes == 10),
                () => _customPreset(isAr, state)),
          ],
        ),
        SizedBox(height: 26),
        Center(
          child: SizedBox(
            width: 272,
            height: 272,
            child: Stack(
              alignment: Alignment.center,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    size: const Size(272, 272),
                    painter: _RingPainter(
                      fraction: remainingFraction,
                      color: ringColor,
                      track: isDark ? _colBorderDark : _colTrack,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? _colTealDark : _colBlueSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(phaseLabel,
                          style: TextStyle(
                              color: isDark ? _colCream : _colTeal,
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                    ),
                    SizedBox(height: 6),
                    Text(_fmt(state.remainingSeconds),
                        style: TextStyle(
                            color: _text(isDark),
                            fontSize: 66,
                            fontWeight: FontWeight.bold,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ])),
                    if (state.matiere != null)
                      Text(state.matiere!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _colMuted, fontSize: 14)),
                  ],
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 4; i++) ...[
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < state.completedInCycle
                      ? _colTeal
                      : Colors.transparent,
                  border: Border.all(
                      color: i < state.completedInCycle ? _colTeal : _colMuted,
                      width: 1.6),
                ),
              ),
              if (i < 3) SizedBox(width: 8),
            ],
          ],
        ),
        SizedBox(height: 8),
        Text(
          isAr
              ? 'كملت ${state.completedInCycle} من 4 جلسات في الدورة هذي'
              : '${state.completedInCycle} sessions sur 4 dans ce cycle',
          textAlign: TextAlign.center,
          style: TextStyle(color: _colMuted, fontSize: 13.5),
        ),
        SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: FilledButton.icon(
                onPressed: () =>
                    state.running ? notifier.pause() : notifier.start(),
                icon: Icon(state.running ? Icons.pause : Icons.play_arrow),
                label: Text(startLabel,
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                style: FilledButton.styleFrom(
                  backgroundColor: _colPink,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: () => notifier.reset(),
                icon: Icon(Icons.replay, size: 18),
                label: Text(isAr ? 'عاود' : 'Reset'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _text(isDark),
                  backgroundColor: _card(isDark),
                  side: BorderSide(color: _border(isDark)),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: () => notifier.skip(),
                icon: Icon(Icons.skip_next, size: 18),
                label: Text(isAr ? 'تخطّى' : 'Passer'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _text(isDark),
                  backgroundColor: _card(isDark),
                  side: BorderSide(color: _border(isDark)),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: _cardDeco(isDark, radius: 18),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _colPinkSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child:
                    Icon(Icons.music_note_outlined, color: _colPink, size: 20),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isAr ? 'الموسيقى مع المؤقّت' : 'Musique avec le timer',
                        style: TextStyle(
                            color: _text(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 15)),
                    Text(
                        isAr
                            ? 'تبدا مع التركيز، تقف في الراحة وترجع وحدها'
                            : 'Démarre avec le focus, pause pendant la pause',
                        style: TextStyle(color: _colMuted, fontSize: 12.5)),
                  ],
                ),
              ),
              Switch(
                value: state.musicWithTimer,
                activeTrackColor: _colTeal,
                onChanged: notifier.setMusicWithTimer,
              ),
            ],
          ),
        ),
        SizedBox(height: 10),
        Text(
          state.running
              ? (isAr
                  ? 'التنبيه يوصلّك حتى لو خرجت من التطبيق.'
                  : 'Tu seras alerté même si tu quittes l\'app.')
              : (isAr
                  ? 'الموسيقى واقفة في الراحة — ترجع مع الجلسة الجاية.'
                  : 'La musique s\'arrête en pause et revient à la session suivante.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: _colMuted, fontSize: 12.5),
        ),
        if (_prof) _profDsHint(isAr, isDark),
        if (state.exactAlarmGranted == false && !isDesktop)
          TextButton.icon(
            onPressed: () => notifier.requestExactAlarmPermission(),
            icon: Icon(Icons.alarm_on_outlined, size: 18),
            label: Text(isAr
                ? 'فعّل التنبيه في وقتو بالضبط'
                : 'Activer l\'alerte à l\'heure exacte'),
          ),
        SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: _cardDeco(isDark, radius: 18),
          child: Row(
            children: [
              Icon(Icons.notifications_outlined, color: _colTeal, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                    isAr ? 'صوت في نهاية الجلسة' : 'Son à la fin de la session',
                    style: TextStyle(color: _text(isDark), fontSize: 14.5)),
              ),
              Switch(
                value: state.chimeEnabled,
                activeTrackColor: _colTeal,
                onChanged: notifier.setChimeEnabled,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _profDsHint(bool isAr, bool isDark) {
    final exams = ref.watch(examsProvider).exams;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final upcoming = exams
        .where((e) =>
            e.isActive &&
            (DateTime.tryParse(e.date)
                    ?.isAfter(today.subtract(const Duration(days: 1))) ??
                false))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (upcoming.isEmpty) return const SizedBox.shrink();
    final exam = upcoming.first;
    final days = DateTime.parse(exam.date).difference(today).inDays;
    final title = isAr && exam.courseTitleAr.isNotEmpty
        ? exam.courseTitleAr
        : exam.courseTitleFr;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        isAr
            ? 'أقرب DS/امتحان: $title ${days <= 0 ? 'اليوم' : days == 1 ? 'غدوة' : 'بعد $days أيام'} — حضّرلو بجلسة تركيز.'
            : 'Prochain DS/examen : $title ${days <= 0 ? "aujourd'hui" : days == 1 ? 'demain' : 'dans $days j'} — prépare-le en focus.',
        textAlign: TextAlign.center,
        style: TextStyle(color: _colMuted, fontSize: 12.5),
      ),
    );
  }

  void _pickMatiere(
      bool isAr, bool isDark, PomodoroState state, List<Matiere> matieres) {
    final notifier = ref.read(pomodoroProvider.notifier);
    String nameOf(Matiere m) => (isAr ? m.titleAr : m.titleFr).isNotEmpty
        ? (isAr ? m.titleAr : m.titleFr)
        : m.courseCode;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _card(isDark),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            ListTile(
              leading: Icon(Icons.block_outlined),
              title: Text(isAr ? 'بلا مادّة' : 'Sans matière'),
              trailing: state.matiere == null
                  ? Icon(Icons.check, color: _colTeal)
                  : null,
              onTap: () {
                notifier.setMatiere(null);
                Navigator.of(sheetContext).pop();
              },
            ),
            for (final m in matieres)
              ListTile(
                leading: Icon(Icons.menu_book_outlined, color: _colTeal),
                title: Text(nameOf(m)),
                trailing: state.matiere == nameOf(m)
                    ? Icon(Icons.check, color: _colTeal)
                    : null,
                onTap: () {
                  notifier.setMatiere(nameOf(m));
                  Navigator.of(sheetContext).pop();
                },
              ),
            ListTile(
              leading: Icon(Icons.edit_outlined),
              title: Text(isAr ? 'مادّة أخرى…' : 'Autre matière…'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _customMatiere(isAr);
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- page 2
  Widget _musicPage(bool isAr, bool isDark, PomodoroState state) {
    final tabs = <(String, int?)>[
      (
        isAr
            ? (isDesktop ? 'الموسيقى متاعي' : 'موسيقى التليفون')
            : (isDesktop ? 'Ma musique' : 'Mon téléphone'),
        state.playlist.length
      ),
      ('YouTube', null),
      (isAr ? 'أصوات هادية' : 'Ambiance', null),
    ];
    // Fixed tabs on top; the tab content fills the rest of the page
    // so the song list scrolls in its own area and the player card
    // stays visible (preview musique-player-fixe). On wide desktop
    // windows the player moves beside the list instead of below it.
    final tabBar = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? _colDarkSurface : _colPanelAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border(isDark)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < 3; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _setMusicTab(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                    color: _musicTab == i ? _card(isDark) : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: _musicTab == i
                        ? Border.all(color: _colTeal, width: 1.4)
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(tabs[i].$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _musicTab == i
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: _musicTab == i
                                    ? (isDark ? _colCream : _colTeal)
                                    : _colMuted)),
                      ),
                      if (tabs[i].$2 != null) ...[
                        SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 1),
                          decoration: BoxDecoration(
                            color: _colTeal,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text('${tabs[i].$2}',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    // Only the list area swaps between tabs; the player card stays
    // pinned, immobile, same size on all three.
    final listArea = _musicTab == 0
        ? _phoneMusic(isAr, isDark, state)
        : _musicTab == 1
            ? _youtube(isAr, isDark)
            : _ambiance(isAr, isDark, state);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (isWideWidth(constraints.maxWidth)) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      if (useOfficialYouTubePlayer) ...[
                        _stickyTimerCard(isAr, isDark, state),
                        const SizedBox(height: 10),
                      ],
                      tabBar,
                      const SizedBox(height: 10),
                      Expanded(child: listArea),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                SizedBox(
                  width: 400,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [_playerCard(isAr, isDark, state)],
                  ),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: Column(
            children: [
              if (useOfficialYouTubePlayer) ...[
                _stickyTimerCard(isAr, isDark, state),
                const SizedBox(height: 6),
              ],
              tabBar,
              const SizedBox(height: 6),
              Expanded(child: listArea),
              if (!(useOfficialYouTubePlayer && _musicTab == 1)) ...[
                const SizedBox(height: 5),
                _playerCard(isAr, isDark, state),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _sortChip(bool isAr, bool isDark, MusicSortMode mode, String label,
      PomodoroState state) {
    final selected = state.sortMode == mode;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => ref.read(pomodoroProvider.notifier).setSortMode(mode),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color:
                selected ? _colLime : (isDark ? _colDarkSurface : Colors.white),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? _colLime : _border(isDark)),
          ),
          child: Text(label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected ? _colInk : _text(isDark))),
        ),
      ),
    );
  }

  Widget _trackArtwork(bool isAr, MusicTrack track, Color fallback) {
    final placeholder = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: fallback,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.music_note, color: _colInk, size: 18),
    );
    // Offline YouTube download: its thumbnail, decoded small.
    if (track.source == 'youtube-download' && track.artworkUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(track.artworkUrl,
            width: 36,
            height: 36,
            cacheWidth: 72,
            cacheHeight: 72,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stack) => placeholder),
      );
    }
    if (!track.isPhone) return placeholder;
    return FutureBuilder<Uint8List?>(
      future: ref.read(pomodoroProvider.notifier).trackArtwork(track),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return placeholder;
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(bytes,
              width: 42,
              height: 42,
              cacheWidth: 88,
              cacheHeight: 88,
              fit: BoxFit.cover),
        );
      },
    );
  }

  Widget _phoneMusic(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final colors = [
      _colPink,
      _colYellow,
      _colLime,
      const Color(0xFF7FC4E8),
    ];
    final query = _search.trim().toLowerCase();
    bool matches(MusicTrack t) =>
        query.isEmpty ||
        t.name.toLowerCase().contains(query) ||
        t.artist.toLowerCase().contains(query) ||
        t.album.toLowerCase().contains(query);
    final filtered = <int>[
      for (var i = 0; i < state.playlist.length; i++)
        if (matches(state.playlist[i])) i,
    ];
    final canDrag = state.sortMode == MusicSortMode.manual && query.isEmpty;

    Widget trackRow(int i, {required bool draggable}) {
      final track = state.playlist[i];
      final isCurrent = i == state.currentTrackIndex;
      final subtitle = [
        if (track.artist.isNotEmpty) track.artist,
        if (track.source == 'youtube-download')
          'offline'
        else if (track.album.isNotEmpty)
          track.album,
        if (track.artist.isEmpty && track.album.isEmpty)
          isAr
              ? (isDesktop ? 'من المجلّد' : 'من التليفون')
              : (isDesktop ? 'Depuis le dossier' : 'Depuis le téléphone'),
      ].join(' · ');
      final duration = track.durationMs > 0
          ? track.duration
          : (isCurrent ? state.musicDuration : Duration.zero);
      return InkWell(
        key: ValueKey(track.key),
        borderRadius: BorderRadius.circular(14),
        onTap: () => notifier.playTrack(i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: _card(isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: isCurrent ? _colPink : _border(isDark),
                width: isCurrent ? 1.6 : 1),
          ),
          child: Row(
            children: [
              _trackArtwork(isAr, track, colors[i % colors.length]),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(track.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: _text(isDark),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14)),
                        ),
                        if (track.source == 'youtube-download') ...[
                          SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF0000),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Text('YouTube',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _colMuted, fontSize: 11.5)),
                  ],
                ),
              ),
              if (isCurrent && state.musicPlaying)
                Icon(Icons.equalizer, color: _colPink, size: 18)
              else if (duration > Duration.zero)
                Text(_fmtDuration(duration),
                    style: TextStyle(color: _colMuted, fontSize: 12)),
              if (!track.isPhone)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(5),
                  constraints:
                      const BoxConstraints(minWidth: 40, minHeight: 40),
                  icon: Icon(Icons.delete_outline, color: _colMuted, size: 18),
                  tooltip: isAr ? 'نحّي' : 'Retirer',
                  onPressed: () => notifier.removeTrack(i),
                ),
              if (draggable)
                ReorderableDragStartListener(
                  index: i,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Icon(Icons.drag_handle, color: _colMuted, size: 19),
                  ),
                )
              else
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.drag_handle,
                      color: Color(0xFFC9C2B4), size: 19),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.libraryStatus != MusicLibraryStatus.granted) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: _cardDeco(isDark, radius: 18),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _colYellow,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.library_music_outlined,
                      color: _colInk, size: 20),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isDesktop
                        ? (isAr
                            ? 'اختار مجلّد الموسيقى متاعك في الـ PC، وأغانيك تظهر وحدها.'
                            : 'Choisis ton dossier musique sur le PC, tes morceaux apparaissent tout seuls.')
                        : state.libraryStatus == MusicLibraryStatus.denied
                            ? (isAr
                                ? 'الإذن ترفض، ما نشوفوش مكتبة التليفون. عاود اطلب الإذن ولا زيد ملفات بيدك.'
                                : "Autorisation refusée : on ne voit pas la bibliothèque. Réessaie, ou ajoute des fichiers.")
                            : (isAr
                                ? 'اسمح لـ Mon Campus يقرا موسيقى التليفون، وتظهر أغانيك الكل وحدها.'
                                : 'Autorise Mon Campus à lire la musique du téléphone, tes morceaux apparaissent tout seuls.'),
                    style: TextStyle(
                        color: _text(isDark), fontSize: 13, height: 1.35),
                  ),
                ),
                SizedBox(width: 10),
                FilledButton(
                  onPressed: state.libraryStatus == MusicLibraryStatus.loading
                      ? null
                      : () => notifier.requestPhoneLibrary(),
                  style: FilledButton.styleFrom(
                    backgroundColor: _colTeal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: state.libraryStatus == MusicLibraryStatus.loading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Text(isAr
                          ? (isDesktop ? 'اختار' : 'اسمح')
                          : (isDesktop ? 'Choisir' : 'Autoriser')),
                ),
              ],
            ),
          ),
          SizedBox(height: 12),
        ],
        TextField(
          onChanged: (v) => setState(() => _search = v),
          decoration: InputDecoration(
            hintText: isAr
                ? 'لوّج على أغنية ولا فنان…'
                : 'Chercher un morceau ou un artiste…',
            prefixIcon: Icon(Icons.search, color: _colMuted, size: 19),
            prefixIconConstraints:
                const BoxConstraints(minWidth: 40, minHeight: 36),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            hintStyle: TextStyle(fontSize: 13),
            filled: true,
            fillColor: _card(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: _border(isDark)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: _border(isDark)),
            ),
          ),
        ),
        SizedBox(height: 6),
        Row(
          children: [
            _sortChip(isAr, isDark, MusicSortMode.newest,
                isAr ? 'من الجديد للقديم' : 'Plus récents', state),
            SizedBox(width: 8),
            _sortChip(isAr, isDark, MusicSortMode.az, 'A-Z', state),
            SizedBox(width: 8),
            _sortChip(isAr, isDark, MusicSortMode.manual,
                isAr ? 'ترتيبي' : 'Mon ordre', state),
          ],
        ),
        SizedBox(height: 6),
        Expanded(
          child: Container(
            key: const ValueKey('local-music-list'),
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1B1822) : const Color(0xFFF7EFD8),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _border(isDark)),
            ),
            child: state.playlist.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        state.libraryStatus == MusicLibraryStatus.granted
                            ? (isAr
                                ? (isDesktop
                                    ? 'ما لقينا حتى أغنية في المجلّد. زيد ملفات بيدك لتحت.'
                                    : 'ما لقينا حتى أغنية في التليفون. زيد ملفات بيدك لتحت.')
                                : (isDesktop
                                    ? 'Aucun morceau dans le dossier. Ajoute des fichiers ci-dessous.'
                                    : 'Aucun morceau sur le téléphone. Ajoute des fichiers ci-dessous.'))
                            : (isAr
                                ? (isDesktop
                                    ? 'اختار مجلّد الموسيقى وتشغّل أغانيك وقت التركيز، يخدمو offline.'
                                    : 'زيد أغاني من تلفونك وتشغّلهم وقت التركيز، يخدمو offline.')
                                : (isDesktop
                                    ? 'Choisis ton dossier musique, ils marchent offline.'
                                    : 'Ajoute des morceaux depuis ton téléphone, ils marchent offline.')),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _colMuted, height: 1.45),
                      ),
                    ),
                  )
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          isAr
                              ? 'ما لقينا حتى أغنية بالاسم هذا.'
                              : 'Aucun morceau trouvé.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _colMuted),
                        ),
                      )
                    : canDrag
                        ? ReorderableListView.builder(
                            scrollController: _localScroll,
                            scrollCacheExtent:
                                const ScrollCacheExtent.pixels(400),
                            buildDefaultDragHandles: false,
                            itemExtent: 56,
                            itemCount: state.playlist.length,
                            onReorderItem: notifier.reorderTrack,
                            itemBuilder: (context, i) => Padding(
                              key: ValueKey('row-${state.playlist[i].key}'),
                              padding: const EdgeInsets.only(bottom: 5),
                              child: trackRow(i, draggable: true),
                            ),
                          )
                        : ListView.builder(
                            controller: _localScroll,
                            scrollCacheExtent:
                                const ScrollCacheExtent.pixels(400),
                            itemExtent: 56,
                            itemCount: filtered.length,
                            itemBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child:
                                  trackRow(filtered[index], draggable: false),
                            ),
                          ),
          ),
        ),
        SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => notifier.pickMusicFiles(),
                icon: Icon(Icons.add, size: 16),
                label: Text(isAr ? 'زيد ملفات بيدي' : 'Ajouter des fichiers'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? _colCream : _colTeal,
                  backgroundColor: _card(isDark),
                  side: BorderSide(color: _border(isDark)),
                  textStyle: const TextStyle(fontSize: 13),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
            if (state.libraryStatus == MusicLibraryStatus.granted) ...[
              SizedBox(width: 10),
              IconButton.filledTonal(
                onPressed: () => notifier.refreshPhoneLibrary(),
                icon: Icon(Icons.refresh, size: 18),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                tooltip: isAr
                    ? (isDesktop ? 'عاود اقرا المجلّد' : 'عاود اقرا التليفون')
                    : (isDesktop ? 'Relire le dossier' : 'Relire le téléphone'),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _playerCard(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final duration = state.musicDuration;
    final position =
        state.musicPosition > duration ? duration : state.musicPosition;
    final track = state.currentTrack;
    // Blurred artwork background, kept light on purpose: the artwork
    // is already a 192px MediaStore thumbnail, decoded here at 128px
    // (about 64KB in RAM), blurred once inside a RepaintBoundary so
    // the per-second position updates never repaint it. No artwork
    // (picked file / nothing playing) keeps the plain ink card.
    return Container(
      key: const ValueKey('music-player-card'),
      decoration: BoxDecoration(
        color: isDark ? _colPlayer : _colInk,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? _colBorderDark : _colInk),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            if (track != null && track.isYoutube && track.artworkUrl.isNotEmpty)
              Positioned.fill(
                child: RepaintBoundary(
                  key: ValueKey('player-bg-${track.key}'),
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Transform.scale(
                      scale: 1.25,
                      child: Image.network(
                        track.artworkUrl,
                        fit: BoxFit.cover,
                        cacheWidth: 128,
                        cacheHeight: 128,
                        gaplessPlayback: true,
                        errorBuilder: (context, error, stack) =>
                            const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
            if (track != null && track.isPhone)
              Positioned.fill(
                child: RepaintBoundary(
                  key: ValueKey('player-bg-${track.key}'),
                  child: FutureBuilder<Uint8List?>(
                    future: notifier.trackArtwork(track),
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      if (bytes == null || bytes.isEmpty) {
                        return const SizedBox.expand();
                      }
                      return ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Transform.scale(
                          scale: 1.25,
                          child: Image.memory(
                            bytes,
                            fit: BoxFit.cover,
                            cacheWidth: 128,
                            cacheHeight: 128,
                            gaplessPlayback: true,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x73000000), Color(0xAD000000)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: Column(
                children: [
                  Text(
                    state.currentTrack?.name ??
                        (isAr
                            ? 'ما فما حتى أغنية مختارة'
                            : 'Aucun morceau choisi'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15),
                  ),
                  SizedBox(height: 2),
                  Text(
                      state.youtubeDownloading
                          ? (isAr
                              ? 'ننزّلو الصوت باش يخدم offline…${state.youtubeDownloadProgress == null ? '' : ' ${(state.youtubeDownloadProgress! * 100).round()}%'}'
                              : "Téléchargement de l'audio pour l'écoute offline…${state.youtubeDownloadProgress == null ? '' : ' ${(state.youtubeDownloadProgress! * 100).round()}%'}")
                          : state.musicLoading
                              ? (isAr
                                  ? 'نحضّرو الصوت من YouTube…'
                                  : "Préparation de l'audio YouTube…")
                              : state.currentTrack?.isYoutube == true
                                  ? '${state.currentTrack!.artist.isEmpty ? 'YouTube' : state.currentTrack!.artist} · YouTube'
                                  : state.currentTrack != null &&
                                          state.currentTrack!.artist.isNotEmpty
                                      ? '${state.currentTrack!.artist} · offline'
                                      : (isAr
                                          ? 'من التليفون · offline'
                                          : 'Téléphone · offline'),
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 11.5)),
                  if (state.musicLoadFailed)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.error_outline,
                              color: Colors.white70, size: 17),
                          SizedBox(width: 6),
                          Text(
                              isAr
                                  ? 'ما تخدمش الصوت هذا.'
                                  : "Cet audio n'a pas démarré.",
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 12.5)),
                          TextButton.icon(
                            onPressed: notifier.retryMusic,
                            icon: Icon(Icons.refresh, size: 17),
                            label: Text(isAr ? 'عاود' : 'Réessayer'),
                            style:
                                TextButton.styleFrom(foregroundColor: _colLime),
                          ),
                        ],
                      ),
                    ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: _colLime,
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.25),
                      thumbColor: _colLime,
                      overlayColor: _colLime.withValues(alpha: 0.2),
                      trackHeight: 3,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 7),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 14),
                    ),
                    child: SizedBox(
                      height: 30,
                      child: Slider(
                        value: duration.inMilliseconds == 0
                            ? 0
                            : position.inMilliseconds / duration.inMilliseconds,
                        onChanged: duration.inMilliseconds == 0
                            ? null
                            : (v) => notifier.seekMusic(Duration(
                                milliseconds:
                                    (v * duration.inMilliseconds).round())),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmtDuration(position),
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 11.5)),
                      Text(
                          duration == Duration.zero
                              ? '--:--'
                              : _fmtDuration(duration),
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 11.5)),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(6),
                        constraints:
                            const BoxConstraints(minWidth: 40, minHeight: 40),
                        onPressed: notifier.toggleShuffle,
                        tooltip: isAr ? 'عشوائي' : 'Aléatoire',
                        icon: Icon(Icons.shuffle,
                            color: state.shuffle
                                ? _colLime
                                : Colors.white.withValues(alpha: 0.55),
                            size: 20),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(6),
                        constraints:
                            const BoxConstraints(minWidth: 40, minHeight: 40),
                        onPressed: !state.hasMusicQueue
                            ? null
                            : () => notifier.previousTrack(),
                        icon: Icon(Icons.skip_previous,
                            color: Colors.white, size: 26),
                      ),
                      SizedBox(width: 10),
                      SizedBox(
                        width: 52,
                        height: 52,
                        child: FilledButton(
                          onPressed: !state.hasMusicQueue
                              ? null
                              : () => notifier.toggleMusic(),
                          style: FilledButton.styleFrom(
                            shape: const CircleBorder(),
                            backgroundColor: _colLime,
                            foregroundColor: _colInk,
                            padding: EdgeInsets.zero,
                          ),
                          child: state.musicLoading
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 3, color: _colInk),
                                )
                              : Icon(
                                  state.musicPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  size: 28),
                        ),
                      ),
                      SizedBox(width: 10),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(6),
                        constraints:
                            const BoxConstraints(minWidth: 40, minHeight: 40),
                        onPressed: !state.hasMusicQueue
                            ? null
                            : () => notifier.nextTrack(),
                        icon: Icon(Icons.skip_next,
                            color: Colors.white, size: 26),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(6),
                        constraints:
                            const BoxConstraints(minWidth: 40, minHeight: 40),
                        onPressed: notifier.cycleRepeatMode,
                        tooltip: isAr ? 'تكرار' : 'Répéter',
                        icon: Icon(
                            state.repeatMode == MusicRepeatMode.one
                                ? Icons.repeat_one
                                : Icons.repeat,
                            color: state.repeatMode == MusicRepeatMode.off
                                ? Colors.white.withValues(alpha: 0.55)
                                : _colLime,
                            size: 20),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ytRow(bool isAr, bool isDark, YtVideo video,
      {required bool draggable, int index = 0}) {
    final state = ref.watch(pomodoroProvider);
    final session = YoutubeEmbedSession.instance;
    final isCurrent = useOfficialYouTubePlayer
        ? session.videoId == video.id
        : state.currentTrack?.isYoutube == true &&
            state.currentTrack!.path == video.id;
    final ytPlaying =
        useOfficialYouTubePlayer ? session.playing : state.musicPlaying;
    return Container(
      key: ValueKey('yt-${video.id}'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _card(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: isCurrent ? const Color(0xFFFF0000) : _border(isDark),
            width: isCurrent ? 1.6 : 1),
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _playYtVideo(isAr, video),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                video.thumbnail,
                width: 78,
                height: 44,
                cacheWidth: 156,
                cacheHeight: 88,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Container(
                  width: 78,
                  height: 44,
                  color: const Color(0xFFFF0000),
                  child: Icon(Icons.play_arrow, color: Colors.white),
                ),
              ),
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: () => _playYtVideo(isAr, video),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (knownLiveYtIds.contains(video.id))
                    Container(
                      margin: const EdgeInsets.only(bottom: 3),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF0000),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                          isAr
                              ? 'LIVE · ما يتلعبش هنا'
                              : 'LIVE · non lisible ici',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold)),
                    ),
                  Text(video.title(isAr),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: _text(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          height: 1.15)),
                  SizedBox(height: 2),
                  Text(
                      '${video.channel.isEmpty ? 'YouTube' : video.channel} · ${useOfficialYouTubePlayer ? (isCurrent && ytPlaying ? (isAr ? 'يخدم توا في المشغّل الرسمي' : 'en lecture dans le lecteur officiel') : (isAr ? 'المشغّل الرسمي · يخدم كان وهو باين' : 'lecteur officiel · visible uniquement')) : (isCurrent && state.musicPlaying ? (isAr ? 'يخدم توا · في الخلفية زادة' : 'en lecture · arrière-plan OK') : (isAr ? 'صوت في الخلفية' : 'audio en arrière-plan'))}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _colMuted, fontSize: 11.5)),
                ],
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon: Icon(
                isCurrent && ytPlaying
                    ? Icons.pause_circle_filled
                    : Icons.play_circle_fill,
                color: Color(0xFFFF0000),
                size: 26),
            tooltip: isAr ? 'شغّل' : 'Lire',
            onPressed: () => useOfficialYouTubePlayer
                ? _playYtVideo(isAr, video)
                : isCurrent
                    ? ref.read(pomodoroProvider.notifier).toggleMusic()
                    : _playYtVideo(isAr, video),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: _text(isDark), size: 20),
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            tooltip: isAr ? 'عدّل القائمة' : 'Modifier la liste',
            onSelected: (choice) {
              if (choice == 'edit') _editYtVideoDialog(isAr, video);
              if (choice == 'delete') _deleteYtVideoDialog(isAr, video);
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'edit',
                child: Row(children: [
                  Icon(Icons.edit_outlined, size: 19),
                  SizedBox(width: 10),
                  Text(isAr ? 'عدّل العنوان' : 'Modifier le titre'),
                ]),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(children: [
                  Icon(Icons.delete_outline, size: 19, color: _colPink),
                  SizedBox(width: 10),
                  Text(isAr ? 'نحّي من القائمة' : 'Retirer de la liste'),
                ]),
              ),
            ],
          ),
          if (draggable)
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                child: Icon(Icons.drag_handle, color: _colMuted, size: 20),
              ),
            ),
        ],
      ),
    );
  }

  /// Sticky Pomodoro timer card (preview): pinned above the
  /// Musique tabs so the timer stays visible and operable while
  /// the YouTube list scrolls. Android/Windows only.
  Widget _stickyTimerCard(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final isFocus = state.phase == PomodoroPhase.focus;
    final ringColor =
        isFocus ? const Color(0xFF38BDF8) : const Color(0xFF34D399);
    final fraction = state.totalSeconds <= 0
        ? 0.0
        : (state.remainingSeconds / state.totalSeconds).clamp(0.0, 1.0);
    final sessionNo = (state.completedInCycle % 4) + 1;
    return Container(
      key: const ValueKey('sticky-timer-card'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2B2260), Color(0xFF3A1F56)],
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF5546A8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          // Tapping the Focus ring/label returns to the Pomodoro
          // page (user-confirmed); reset/pause on the right keep
          // their own behaviour and never navigate.
          GestureDetector(
            key: const ValueKey('sticky-timer-focus-ring'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _setPage(0),
            child: Semantics(
              button: true,
              label: isAr ? 'ارجع للبومودورو' : 'Retour au Pomodoro',
              child: SizedBox(
                width: 48,
                height: 48,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(48, 48),
                      painter: _RingPainter(
                        fraction: fraction,
                        color: ringColor,
                        track: Colors.white.withValues(alpha: 0.18),
                        stroke: 5,
                      ),
                    ),
                    Text(
                        isFocus
                            ? (isAr ? 'تركيز' : 'Focus')
                            : (isAr ? 'راحة' : 'Pause'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(_fmt(state.remainingSeconds),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      )),
                ),
                Text(
                  isFocus
                      ? (isAr
                          ? 'الجلسة $sessionNo من 4'
                          : 'Session $sessionNo sur 4')
                      : (isAr
                          ? 'استراحة · بعدها الجلسة $sessionNo'
                          : 'Pause · ensuite session $sessionNo'),
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 11.5),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('sticky-timer-reset'),
            onPressed: () => notifier.reset(),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon:
                const Icon(Icons.restart_alt, color: Colors.white70, size: 21),
            tooltip: isAr ? 'رجّع التايمر' : 'Réinitialiser',
          ),
          InkWell(
            key: const ValueKey('sticky-timer-play-pause'),
            borderRadius: BorderRadius.circular(999),
            onTap: () => state.running ? notifier.pause() : notifier.start(),
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                    colors: [Color(0xFF7C5CFF), Color(0xFFEC4899)]),
              ),
              child: Icon(state.running ? Icons.pause : Icons.play_arrow,
                  color: Colors.white, size: 24),
            ),
          ),
        ],
      ),
    );
  }

  /// Official YouTube panel (Android/Windows, preview exactly):
  /// visible 16/9 official player, title, amber pause notice,
  /// saved account-synced list, add-by-link only.
  Widget _youtubeOfficial(bool isAr, bool isDark) {
    final session = YoutubeEmbedSession.instance;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final current =
            _ytVideos.where((v) => v.id == session.videoId).firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                const YoutubeEmbedPlayer(),
                if (!session.hasVideo)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Text(
                          isAr
                              ? 'اختار فيديو من قائمتك باش يخدم هنا'
                              : 'Choisis une vidéo de ta liste',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 14),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            // Photo-1 header/subtitle/amber banner removed at his
            // word: only the selected track name stays, one small
            // line; nothing when no track is selected. The freed
            // space goes to the list below.
            if (current != null || session.title.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                current?.title(isAr) ?? session.title,
                key: const ValueKey('youtube-track-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: _text(isDark),
                    fontWeight: FontWeight.bold,
                    fontSize: 14),
              ),
            ],
            if (session.hasError) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isAr
                          ? 'ما نجمناش نشغّلو الفيديو، تحقق من الـ connexion وعاود.'
                          : 'Impossible de lire la vidéo, vérifie la connexion et réessaie.',
                      style: TextStyle(color: _text(isDark), fontSize: 13),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: current == null
                        ? null
                        : () => _playYtVideo(isAr, current),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(isAr ? 'عاود' : 'Réessayer'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ytLinkController,
                    keyboardType: TextInputType.url,
                    textDirection: TextDirection.ltr,
                    onSubmitted: (_) => _addYtLinkOfficial(isAr),
                    decoration: InputDecoration(
                      hintText: 'youtube.com/watch?v=…',
                      prefixIcon: Icon(Icons.link, color: _colMuted, size: 19),
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 40, minHeight: 36),
                      isDense: true,
                      hintStyle: const TextStyle(fontSize: 13),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      filled: true,
                      fillColor: _card(isDark),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: _border(isDark)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: _border(isDark)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed:
                      _ytLinkBusy ? null : () => _addYtLinkOfficial(isAr),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF7C5CFF),
                    foregroundColor: Colors.white,
                    textStyle: const TextStyle(fontSize: 13.5),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(_ytLinkBusy
                      ? (isAr ? 'نزيد…' : 'Ajout…')
                      : (isAr ? 'زيد' : 'Ajouter')),
                ),
              ],
            ),
            if (_ytLinkError.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(_ytLinkError,
                  style:
                      const TextStyle(color: Color(0xFFF59E0B), fontSize: 13)),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? 'قائمتك المحفوظة' : 'Ta liste enregistrée',
                    style: TextStyle(
                        color: _text(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 15),
                  ),
                ),
                Text(isAr ? 'متزامنة مع حسابك' : 'Synchronisée avec ton compte',
                    style: TextStyle(color: _colMuted, fontSize: 11.5)),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: _text(isDark), size: 20),
                  padding: const EdgeInsets.all(4),
                  constraints:
                      const BoxConstraints(minWidth: 40, minHeight: 40),
                  tooltip: isAr ? 'خيارات القائمة' : 'Options de la liste',
                  onSelected: (choice) {
                    if (choice == 'restore') _restoreYtDefaultsDialog(isAr);
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'restore',
                      child: Row(children: [
                        const Icon(Icons.restart_alt, size: 19),
                        const SizedBox(width: 10),
                        Text(isAr
                            ? 'رجّع القائمة الأصلية'
                            : "Restaurer la liste d'origine"),
                      ]),
                    ),
                  ],
                ),
              ],
            ),
            Expanded(
              child: _ytVideos.isEmpty
                  ? Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: _cardDeco(isDark),
                        child: Text(
                          isAr
                              ? 'قائمتك فارغة. الصق رابط YouTube الفوق باش تزيد أول فيديو.'
                              : 'Ta liste est vide. Colle un lien YouTube ci-dessus pour ajouter ta première vidéo.',
                          style: TextStyle(color: _colMuted, height: 1.45),
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      key: const ValueKey('youtube-list'),
                      scrollController: _ytScroll,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                      buildDefaultDragHandles: false,
                      itemCount: _ytVideos.length,
                      onReorderItem: (oldIndex, newIndex) => _saveYtVideos(
                          reorderYtVideos(_ytVideos, oldIndex, newIndex)),
                      itemBuilder: (context, index) => _ytRow(
                          isAr, isDark, _ytVideos[index],
                          draggable: true, index: index),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _youtube(bool isAr, bool isDark) {
    if (useOfficialYouTubePlayer) return _youtubeOfficial(isAr, isDark);
    final pastedId = parseYouTubeVideoId(_ytSearch);
    final searching =
        _ytSearch.trim().isNotEmpty && pastedId == null && !_ytShowResults;
    final videos = searching ? filterYtVideos(_ytVideos, _ytSearch) : _ytVideos;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          onChanged: (v) => setState(() {
            _ytSearch = v;
            _ytShowResults = false;
          }),
          onSubmitted: (_) => _submitYouTubeSearch(isAr),
          decoration: InputDecoration(
            hintText: isAr
                ? 'لوّج في YouTube… ولا الصق رابط'
                : 'Chercher sur YouTube… ou coller un lien',
            prefixIcon: Icon(Icons.search, color: _colMuted),
            suffixIcon: _ytSearch.trim().isEmpty
                ? null
                : IconButton(
                    icon: Icon(
                        pastedId != null
                            ? Icons.play_circle_fill
                            : Icons.search,
                        color: const Color(0xFFFF0000)),
                    tooltip: pastedId != null
                        ? (isAr ? 'شغّل الرابط' : 'Lire le lien')
                        : (isAr ? 'لوّج' : 'Chercher'),
                    onPressed: () => _submitYouTubeSearch(isAr),
                  ),
            filled: true,
            fillColor: _card(isDark),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: _border(isDark)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: _border(isDark)),
            ),
          ),
        ),
        SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                _ytShowResults
                    ? (isAr ? 'نتائج البحث' : 'Résultats YouTube')
                    : (isAr
                        ? 'قائمتك (${_ytVideos.length})'
                        : 'Ta liste (${_ytVideos.length})'),
                style: TextStyle(
                    color: _text(isDark),
                    fontWeight: FontWeight.bold,
                    fontSize: 16),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _addYtVideoDialog(isAr),
              icon: Icon(Icons.add, size: 19),
              label: Text(isAr ? 'زيد فيديو' : 'Ajouter'),
              style: FilledButton.styleFrom(
                backgroundColor: _colLime,
                foregroundColor: _colInk,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: _text(isDark)),
              tooltip: isAr ? 'خيارات القائمة' : 'Options de la liste',
              onSelected: (choice) {
                if (choice == 'restore') _restoreYtDefaultsDialog(isAr);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'restore',
                  child: Row(children: [
                    Icon(Icons.restart_alt, size: 19),
                    SizedBox(width: 10),
                    Text(isAr
                        ? 'رجّع القائمة الأصلية'
                        : "Restaurer la liste d'origine"),
                  ]),
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: 4),
        Text(
          _ytShowResults
              ? (isAr
                  ? 'اضغط باش تشغّل في الخلفية، و+ باش تزيدها لقائمتك.'
                  : 'Touche pour lire en arrière-plan, + pour ajouter à ta liste.')
              : searching
                  ? (isAr
                      ? 'Enter باش تلوّج في YouTube الكل.'
                      : 'Entrée pour chercher dans tout YouTube.')
                  : (isAr
                      ? 'اسحب ≡ باش تبدّل الترتيب، و⋮ باش تعدّل ولا تنحّي.'
                      : 'Glisse ≡ pour réordonner, ⋮ pour modifier ou retirer.'),
          style: TextStyle(color: _colMuted, fontSize: 12.5),
        ),
        SizedBox(height: 12),
        Expanded(
          child: _ytShowResults
              ? _ytResultsView(isAr, isDark)
              : _ytVideos.isEmpty
                  ? Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: _cardDeco(isDark),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr
                                  ? 'قائمتك فارغة. زيد فيديو برابط YouTube، ولا رجّع القائمة الأصلية.'
                                  : "Ta liste est vide. Ajoute une vidéo avec son lien YouTube, ou restaure la liste d'origine.",
                              style: TextStyle(color: _colMuted, height: 1.45),
                            ),
                            SizedBox(height: 12),
                            Wrap(spacing: 10, children: [
                              FilledButton.icon(
                                onPressed: () => _addYtVideoDialog(isAr),
                                icon: Icon(Icons.add, size: 19),
                                label: Text(isAr ? 'زيد فيديو' : 'Ajouter'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _restoreYtDefaultsDialog(isAr),
                                icon: Icon(Icons.restart_alt, size: 19),
                                label: Text(isAr
                                    ? 'القائمة الأصلية'
                                    : "Liste d'origine"),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    )
                  : videos.isEmpty
                      ? Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: _cardDeco(isDark),
                            child: Text(
                              isAr
                                  ? 'ما لقينا حتى فيديو في قائمتك بالكلمة هذي.'
                                  : 'Aucune vidéo de ta liste avec ce mot.',
                              style: TextStyle(color: _colMuted, height: 1.45),
                            ),
                          ),
                        )
                      : searching
                          ? ListView.builder(
                              controller: _ytScroll,
                              scrollCacheExtent:
                                  const ScrollCacheExtent.pixels(600),
                              itemCount: videos.length + 1,
                              itemBuilder: (context, index) => index ==
                                      videos.length
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: _ytNote(isAr, isDark))
                                  : _ytRow(isAr, isDark, videos[index],
                                      draggable: false),
                            )
                          : ReorderableListView.builder(
                              scrollController: _ytScroll,
                              scrollCacheExtent:
                                  const ScrollCacheExtent.pixels(600),
                              buildDefaultDragHandles: false,
                              itemCount: videos.length,
                              onReorderItem: (oldIndex, newIndex) =>
                                  _saveYtVideos(reorderYtVideos(
                                      _ytVideos, oldIndex, newIndex)),
                              footer: Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: _ytNote(isAr, isDark)),
                              itemBuilder: (context, index) => _ytRow(
                                  isAr, isDark, videos[index],
                                  draggable: true, index: index),
                            ),
        ),
      ],
    );
  }

  Widget _ytResultsView(bool isAr, bool isDark) {
    if (_ytSearching) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            SizedBox(height: 12),
            Text(isAr ? 'نلوّجو في YouTube…' : 'Recherche sur YouTube…',
                style: TextStyle(color: _colMuted)),
          ],
        ),
      );
    }
    if (_ytSearchError != null) {
      return Align(
        alignment: Alignment.topCenter,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: _cardDeco(isDark),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_ytSearchError!,
                  style: TextStyle(color: _text(isDark), height: 1.45)),
              SizedBox(height: 12),
              Wrap(spacing: 10, children: [
                FilledButton.icon(
                  onPressed: () => _runYouTubeSearch(isAr),
                  icon: Icon(Icons.refresh, size: 19),
                  label: Text(isAr ? 'عاود' : 'Réessayer'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() => _ytShowResults = false),
                  child: Text(isAr ? 'قائمتي' : 'Ma liste'),
                ),
              ]),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _ytShowResults = false),
            icon: Icon(Icons.arrow_back, size: 18),
            label: Text(isAr ? 'رجوع لقائمتي' : 'Retour à ma liste'),
          ),
        ),
        Expanded(
          child: ListView.builder(
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            itemCount: _ytResults.length,
            itemBuilder: (context, index) =>
                _ytResultRow(isAr, isDark, _ytResults[index]),
          ),
        ),
      ],
    );
  }

  Widget _ytResultRow(bool isAr, bool isDark, YoutubeSearchResult result) {
    final state = ref.watch(pomodoroProvider);
    final isCurrent = state.currentTrack?.isYoutube == true &&
        state.currentTrack!.path == result.id;
    final inList = _ytVideos.any((v) => v.id == result.id);
    return Container(
      key: ValueKey('yt-result-${result.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _card(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: isCurrent ? const Color(0xFFFF0000) : _border(isDark),
            width: isCurrent ? 1.6 : 1),
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _playYtResult(result),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                result.thumbnail,
                width: 96,
                height: 54,
                fit: BoxFit.cover,
                cacheWidth: 192,
                errorBuilder: (context, error, stack) => Container(
                  width: 78,
                  height: 44,
                  color: const Color(0xFFFF0000),
                  child: Icon(Icons.play_arrow, color: Colors.white),
                ),
              ),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: () => _playYtResult(result),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(result.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: _text(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 15)),
                  SizedBox(height: 2),
                  Text(
                      '${result.channel} · ${result.duration == null ? '' : _fmtDuration(result.duration!)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _colMuted, fontSize: 12.5)),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(inList ? Icons.check_circle : Icons.add_circle_outline,
                color: inList ? _colTeal : _colMuted, size: 26),
            tooltip: isAr ? 'زيد لقائمتي' : 'Ajouter à ma liste',
            onPressed: inList ? null : () => _addYtResult(isAr, result),
          ),
          IconButton(
            icon: Icon(
                isCurrent && state.musicPlaying
                    ? Icons.pause_circle_filled
                    : Icons.play_circle_fill,
                color: Color(0xFFFF0000),
                size: 30),
            tooltip: isAr ? 'شغّل' : 'Lire',
            onPressed: () => isCurrent
                ? ref.read(pomodoroProvider.notifier).toggleMusic()
                : _playYtResult(result),
          ),
        ],
      ),
    );
  }

  Widget _ytNote(bool isAr, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDeco(isDark, radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr
                ? 'الصوت يخدم في الخلفية والشاشة مسكرة، مع التحكم في الـ notification. يلزم connexion ديما، ما فماش offline. القائمة هذي متاعك: تزيد وتنحّي وترتّب، وتتسجّل في حسابك.'
                : "L'audio joue en arrière-plan, écran éteint, avec les contrôles dans la notification. Connexion requise, pas d'offline. Cette liste est la tienne : ajoute, retire et réordonne, elle est enregistrée sur ton compte.",
            style: TextStyle(color: _text(isDark), height: 1.5),
          ),
          SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              if (_ytSearch.trim().isEmpty) {
                setState(() => _ytSearch = 'lofi study music');
              }
              _runYouTubeSearch(isAr);
            },
            icon: Icon(Icons.search),
            label: Text(
                isAr ? 'لوّج في YouTube من هنا' : 'Chercher sur YouTube ici'),
            style: OutlinedButton.styleFrom(
              foregroundColor: isDark ? _colCream : _colTeal,
              side: BorderSide(color: _border(isDark)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ambiance(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final sounds = <(String, IconData, String, String, Color)>[
      ('rain', Icons.umbrella_outlined, 'مطر', 'Pluie', _colBlueSoft),
      (
        'library',
        Icons.local_library_outlined,
        'مكتبة',
        'Bibliothèque',
        _colYellowSoft
      ),
      ('sea', Icons.waves_outlined, 'بحر', 'Mer', _colLimeSoft),
    ];
    return ListView(
      children: [
        Text(
          isAr
              ? 'أصوات هادية تتعاود، تنجم تخليهم يخدمو مع الـ timer.'
              : 'Des sons calmes en boucle, à laisser tourner avec le timer.',
          style: TextStyle(color: _colMuted, height: 1.45),
        ),
        SizedBox(height: 14),
        for (final (kind, icon, labelAr, labelFr, bg) in sounds) ...[
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => notifier.toggleAmbient(kind),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _card(isDark),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color:
                        state.ambientKind == kind ? _colTeal : _border(isDark),
                    width: state.ambientKind == kind ? 1.6 : 1),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: _colInk, size: 20),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(isAr ? labelAr : labelFr,
                        style: TextStyle(
                            color: _text(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5)),
                  ),
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: state.ambientKind == kind && state.ambientPlaying
                          ? _colLime
                          : (isDark ? _colBorderDark : _colPanelAlt),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      state.ambientKind == kind && state.ambientPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                      color: _colInk,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 10),
        ],
        Row(
          children: [
            Icon(Icons.volume_down_outlined, color: _colMuted),
            Expanded(
              child: Slider(
                value: state.ambientVolume,
                activeColor: _colTeal,
                onChanged: notifier.setAmbientVolume,
              ),
            ),
            Icon(Icons.volume_up_outlined, color: _colMuted),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- page 3
  Widget _statsPage(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final exams = ref.watch(examsProvider).exams;
    final now = DateTime.now();
    final todaySessions = state.stats.sessionsOn(now);
    final todayMinutes = state.stats.minutesOn(now);
    final week = state.stats.last7DaysMinutes(now);
    final weekMinutes = week.fold(0, (a, b) => a + b);
    final weekSessions = List.generate(7,
            (i) => state.stats.sessionsOn(now.subtract(Duration(days: 6 - i))))
        .fold(0, (a, b) => a + b);
    final maxWeek = week.fold(0, (a, b) => a > b ? a : b);
    final totalMinutes =
        state.stats.minutesByDay.values.fold(0, (a, b) => a + b);
    final top = state.stats.topMatieres();
    final streak = state.stats.streak(now);

    const dayNamesAr = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد'
    ];
    const dayNamesFr = [
      'lundi',
      'mardi',
      'mercredi',
      'jeudi',
      'vendredi',
      'samedi',
      'dimanche'
    ];
    const dayShortAr = [
      'إثنين',
      'ثلاثاء',
      'أربعاء',
      'خميس',
      'جمعة',
      'سبت',
      'أحد'
    ];
    const dayShortFr = ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'];

    // Nearest DS/exam.
    final todayKey = FocusStats.dayKey(now);
    final upcoming = exams
        .where((e) => e.date.compareTo(todayKey) >= 0)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    String? dsChip;
    String? dsName;
    int? dsDays;
    if (upcoming.isNotEmpty) {
      final exam = upcoming.first;
      dsName = (isAr ? exam.courseTitleAr : exam.courseTitleFr).isNotEmpty
          ? (isAr ? exam.courseTitleAr : exam.courseTitleFr)
          : exam.courseCode;
      final d = DateTime.tryParse(exam.date);
      if (d != null) {
        dsDays = DateTime(d.year, d.month, d.day)
            .difference(DateTime(now.year, now.month, now.day))
            .inDays;
        dsChip = isAr
            ? 'DS $dsName ${dsDays <= 0 ? 'اليوم' : dsDays == 1 ? 'غدوة' : 'بعد $dsDays أيام'}'
            : 'DS $dsName ${dsDays <= 0 ? "aujourd'hui" : dsDays == 1 ? 'demain' : 'dans $dsDays j'}';
      }
    }

    final aiText = isAr
        ? 'ركّزت ${_fmtMinutes(todayMinutes, true)} اليوم في $todaySessions جلسات${top.isNotEmpty ? '، وأكثر مادّة ${top.first.key}' : ''}.${dsName != null ? ' DS $dsName ${dsDays != null && dsDays <= 0 ? 'اليوم' : dsDays == 1 ? 'غدوة' : 'بعد $dsDays أيام'} — زيد جلسة أخيرة وارتاح.' : ' كمّل هكا، الاستمرارية هي السر.'}'
        : 'Tu as concentré ${_fmtMinutes(todayMinutes, false)} aujourd\'hui en $todaySessions sessions${top.isNotEmpty ? ', surtout ${top.first.key}' : ''}.${dsName != null ? ' DS $dsName ${dsDays != null && dsDays <= 0 ? "aujourd'hui" : dsDays == 1 ? 'demain' : 'dans $dsDays j'} — encore une session puis repos.' : ' Continue comme ça.'}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        // Teal summary card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: _colTeal,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr
                    ? 'اليوم · ${dayNamesAr[now.weekday - 1]}'
                    : "Aujourd'hui · ${dayNamesFr[now.weekday - 1]}",
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13.5),
              ),
              SizedBox(height: 6),
              Text(
                isAr
                    ? '$todaySessions جلسات · ${_fmtMinutes(todayMinutes, true)}'
                    : '$todaySessions sessions · ${_fmtMinutes(todayMinutes, false)}',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.bold),
              ),
              if (top.isNotEmpty) ...[
                SizedBox(height: 6),
                Text(
                  isAr
                      ? _prof
                          ? 'أكثر نشاط: ${top.first.key}'
                          : 'أكثر مادّة راجعتها: ${top.first.key}'
                      : _prof
                          ? 'Activité principale : ${top.first.key}'
                          : 'Matière la plus révisée : ${top.first.key}',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9), fontSize: 14),
                ),
              ],
              SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (top.isNotEmpty)
                    _tealChip(
                        '${top.first.value ~/ (state.config.focusMinutes == 0 ? 25 : state.config.focusMinutes)} ${isAr ? 'جلسات' : 'sessions'} ${top.first.key}'),
                  if (dsChip != null) _tealChip(dsChip),
                  if (top.isEmpty && dsChip == null)
                    _tealChip(isAr
                        ? 'ابدا أول جلسة اليوم'
                        : 'Commence ta première session'),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: 16),
        // Week chart
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _cardDeco(isDark, radius: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isAr ? 'وقت التركيز هالأسبوع' : 'Focus de la semaine',
                  style: TextStyle(
                      color: _text(isDark),
                      fontWeight: FontWeight.bold,
                      fontSize: 16.5)),
              SizedBox(height: 2),
              Text(
                  isAr
                      ? 'اضغط على نهار باش تشوف التفاصيل'
                      : 'Les 7 derniers jours',
                  style: TextStyle(color: _colMuted, fontSize: 12.5)),
              SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 7; i++) ...[
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            height:
                                maxWeek == 0 ? 8 : 8 + 92 * (week[i] / maxWeek),
                            decoration: BoxDecoration(
                              color: i == 6
                                  ? _colPink
                                  : (isDark
                                      ? const Color(0xFF4A5568)
                                      : const Color(0xFFB9CBD6)),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(8),
                                  bottom: Radius.circular(4)),
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            isAr
                                ? dayShortAr[now
                                        .subtract(Duration(days: 6 - i))
                                        .weekday -
                                    1]
                                : dayShortFr[now
                                        .subtract(Duration(days: 6 - i))
                                        .weekday -
                                    1],
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: i == 6
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: i == 6 ? _colPink : _colMuted),
                          ),
                        ],
                      ),
                    ),
                    if (i < 6) SizedBox(width: 10),
                  ],
                ],
              ),
              SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isAr
                        ? '${dayShortAr[now.subtract(const Duration(days: 6)).weekday - 1]} – اليوم'
                        : '7 derniers jours',
                    style: TextStyle(color: _colMuted, fontSize: 13),
                  ),
                  Text(
                    isAr
                        ? '${_fmtMinutes(weekMinutes, true)} في $weekSessions جلسات'
                        : '${_fmtMinutes(weekMinutes, false)} · $weekSessions sessions',
                    style: TextStyle(
                        color: _text(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5),
                  ),
                ],
              ),
              if (top.isNotEmpty) ...[
                SizedBox(height: 14),
                const Divider(height: 1),
                SizedBox(height: 12),
                for (final entry in top)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(Icons.menu_book_outlined,
                            size: 18, color: _colTeal),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(entry.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _text(isDark))),
                        ),
                        Text(_fmtMinutes(entry.value, isAr),
                            style: TextStyle(color: _colMuted)),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: _cardDeco(isDark, radius: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _colYellowSoft,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(Icons.local_fire_department,
                          color: _colAmber, size: 20),
                    ),
                    SizedBox(height: 10),
                    Text(isAr ? '$streak أيام' : '$streak jours',
                        style: TextStyle(
                            color: _text(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 19)),
                    Text(
                        isAr
                            ? 'متتالية ما تقطعش — من ${streak == 0 ? 'اليوم' : 'أول جلسة'}'
                            : 'de suite, sans casser la chaîne',
                        style: TextStyle(color: _colMuted, fontSize: 12.5)),
                  ],
                ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: _cardDeco(isDark, radius: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _colLimeSoft,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child:
                          Icon(Icons.timer_outlined, color: _colTeal, size: 20),
                    ),
                    SizedBox(height: 10),
                    Text(_fmtMinutes(totalMinutes, isAr),
                        style: TextStyle(
                            color: _text(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 19)),
                    Text(
                        isAr
                            ? 'تركيز في المجموع — $weekSessions جلسات هالأسبوع'
                            : 'de focus au total',
                        style: TextStyle(color: _colMuted, fontSize: 12.5)),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 16),
        // AI companion card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? _colDarkSurface : _colBlueSoft,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: _border(isDark)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: _colTeal,
                    child: Icon(Icons.smart_toy_outlined,
                        color: _colLime, size: 18),
                  ),
                  SizedBox(width: 10),
                  Text(isAr ? 'الرفيق الذكي' : 'Compagnon IA',
                      style: TextStyle(
                          color: _text(isDark),
                          fontWeight: FontWeight.bold,
                          fontSize: 16)),
                ],
              ),
              SizedBox(height: 12),
              Text(aiText,
                  style: TextStyle(
                      color: _text(isDark), height: 1.55, fontSize: 14.5)),
              SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        if (top.isNotEmpty) {
                          notifier.setMatiere(top.first.key);
                        }
                        setState(() => _page = 0);
                        notifier.start();
                      },
                      icon: Icon(Icons.play_arrow, size: 18),
                      label: Text(
                        top.isNotEmpty
                            ? (isAr
                                ? 'ابدا جلسة ${top.first.key}'
                                : 'Session ${top.first.key}')
                            : (isAr ? 'ابدا جلسة' : 'Commencer'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _colYellow,
                        foregroundColor: _colInk,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: () => _tomorrowPlan(isAr, top, dsName, dsDays),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _text(isDark),
                      backgroundColor: _card(isDark),
                      side: BorderSide(color: _border(isDark)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(isAr ? 'خطة غدوة' : 'Plan demain'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tealChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
      ),
      child: Text(label,
          style: TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600)),
    );
  }

  void _tomorrowPlan(
      bool isAr, List<MapEntry<String, int>> top, String? dsName, int? dsDays) {
    final matiere = dsName ?? (top.isNotEmpty ? top.first.key : null);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'خطة غدوة' : 'Plan de demain'),
        content: Text(
          isAr
              ? 'غدوة: جلستين تركيز 25 دقيقة${matiere != null ? ' في $matiere' : ''}، بيناتهم pause، وبعدها راحة. ${dsName != null ? 'DS $dsName ${dsDays != null && dsDays <= 1 ? 'قريب برشا' : 'بعد $dsDays أيام'}، فالمراجعة الخفيفة المنتظمة خير من سهرة كاملة.' : 'الاستمرارية الصغيرة كل نهار هي اللي تجيب النتيجة.'}'
              : 'Demain : deux sessions de 25 min${matiere != null ? ' en $matiere' : ''}, une pause entre les deux, puis repos.',
          style: TextStyle(height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isAr ? 'باهي' : 'OK'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              setState(() => _page = 0);
            },
            child: Text(isAr ? 'نبدا توا' : 'Commencer'),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;

  final double stroke;
  const _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
    this.stroke = 15,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(stroke / 2, stroke / 2) &
        Size(size.width - stroke, size.height - stroke);
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    if (fraction > 0) {
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.stroke != stroke;
}
