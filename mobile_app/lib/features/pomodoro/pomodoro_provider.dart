import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/platform.dart';
import '../../core/services/user_scope.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../auth/auth_provider.dart';
import 'music_audio_handler.dart';
import 'music_logic.dart';
import 'youtube_audio.dart';
import 'yt_dlp_service.dart';
import '../widgets/home_widgets.dart';
import 'pomodoro_logic.dart';

export 'music_logic.dart';
export 'youtube_audio.dart'
    show
        YoutubeSearchResult,
        YoutubeAudioException,
        YoutubeAudioError,
        youtubeAudioErrorMessage,
        youtubeAudioErrorLogCode;

/// One session task shown in the desktop Focus column. Stored
/// locally, scoped to the account like the stats (no server sync).
class FocusTask {
  final String id;
  final String title;
  final bool done;

  const FocusTask({required this.id, required this.title, this.done = false});

  FocusTask copyWith({bool? done}) =>
      FocusTask(id: id, title: title, done: done ?? this.done);

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'done': done};

  factory FocusTask.fromJson(Map<String, dynamic> json) => FocusTask(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        done: json['done'] == true,
      );
}

class PomodoroState {
  final bool loaded;
  final PomodoroPhase phase;
  final bool running;
  final int remainingSeconds;
  final int totalSeconds;
  final int completedInCycle;
  final PomodoroConfig config;
  final String? matiere;
  final FocusStats stats;
  final bool chimeEnabled;

  /// Null until checked; false means the end-of-phase notification
  /// may arrive a little late (inexact alarm) until the student
  /// grants the exact-alarm permission.
  final bool? exactAlarmGranted;

  /// Display / playback queue, already in the chosen sort order.
  final List<MusicTrack> playlist;
  final MusicSortMode sortMode;
  final bool shuffle;
  final MusicRepeatMode repeatMode;
  final MusicLibraryStatus libraryStatus;
  final int phoneTrackCount;
  final int? currentTrackIndex;

  /// Track loaded in the player (local or YouTube), if any.
  final MusicTrack? currentTrack;

  /// True while a YouTube stream is being resolved.
  final bool musicLoading;

  /// True when the current track failed to load (retry offered).
  final bool musicLoadFailed;
  final bool musicPlaying;
  final Duration musicPosition;
  final Duration musicDuration;
  final double musicVolume;
  final bool musicWithTimer;

  /// 'rain' | 'library' | 'sea' | null
  final String? ambientKind;
  final bool ambientPlaying;
  final double ambientVolume;

  /// Friendly message for the UI (never a raw error).
  final String? message;

  /// Active playback queue (local playlist copy or the YouTube list
  /// being played), in play order. Empty until a track is started.
  final List<MusicTrack> queue;
  final int? queueIndex;

  /// Session tasks (desktop Focus column), account-scoped locally.
  final List<FocusTask> tasks;

  /// Android download-then-play fallback in progress (itag 140
  /// M4A to app storage after streaming failed). Progress is
  /// null until the server declares a length.
  final bool youtubeDownloading;
  final double? youtubeDownloadProgress;

  /// Linux yt-dlp: null until checked, false = not installed.
  final bool? ytDlpAvailable;
  final bool ytDlpDownloading;
  final double? ytDlpProgress;
  final String? ytDlpDownloadTitle;

  const PomodoroState({
    this.loaded = false,
    this.phase = PomodoroPhase.focus,
    this.running = false,
    this.remainingSeconds = 25 * 60,
    this.totalSeconds = 25 * 60,
    this.completedInCycle = 0,
    this.config = const PomodoroConfig(),
    this.matiere,
    required this.stats,
    this.chimeEnabled = true,
    this.exactAlarmGranted,
    this.playlist = const [],
    this.sortMode = MusicSortMode.newest,
    this.shuffle = false,
    this.repeatMode = MusicRepeatMode.off,
    this.libraryStatus = MusicLibraryStatus.unknown,
    this.phoneTrackCount = 0,
    this.currentTrackIndex,
    this.currentTrack,
    this.musicLoading = false,
    this.musicLoadFailed = false,
    this.musicPlaying = false,
    this.musicPosition = Duration.zero,
    this.musicDuration = Duration.zero,
    this.musicVolume = 0.8,
    this.musicWithTimer = false,
    this.ambientKind,
    this.ambientPlaying = false,
    this.ambientVolume = 0.6,
    this.message,
    this.queue = const [],
    this.queueIndex,
    this.tasks = const [],
    this.youtubeDownloading = false,
    this.youtubeDownloadProgress,
    this.ytDlpAvailable,
    this.ytDlpDownloading = false,
    this.ytDlpProgress,
    this.ytDlpDownloadTitle,
  });

  double get progress =>
      totalSeconds <= 0 ? 0 : 1 - remainingSeconds / totalSeconds;

  /// Player controls are usable when a queue/track exists.
  bool get hasMusicQueue => currentTrack != null || playlist.isNotEmpty;
}

/// Pomodoro + music. The timer itself is timestamp-based (see
/// [PomodoroEngine]) and persisted, so it survives backgrounding and
/// app kill; its background mechanism is a *scheduled local
/// notification* at the phase end time (exact alarm when granted).
/// Local music additionally runs through the Android media session
/// (see music_audio_handler.dart): notification / lock-screen
/// controls and a mediaPlayback foreground service, so it keeps
/// playing with the screen off or the app in the background.
/// Ambiance stays in-app only.
class PomodoroNotifier extends StateNotifier<PomodoroState> {
  final Ref _ref;
  PomodoroEngine _engine = PomodoroEngine();
  FocusStats _stats = FocusStats();
  String? _matiere;
  bool _chimeEnabled = true;
  bool? _exactAlarmGranted;
  bool _loaded = false;

  List<MusicTrack> _playlist = [];
  List<MusicTrack> _phoneTracks = [];
  List<MusicTrack> _pickedTracks = [];
  List<String> _manualOrder = [];
  MusicSortMode _sortMode = MusicSortMode.newest;
  bool _shuffle = false;
  MusicRepeatMode _repeatMode = MusicRepeatMode.off;
  MusicLibraryStatus _libraryStatus = MusicLibraryStatus.unknown;
  bool _libraryAsked = false;
  String? _musicFolderPath; // Linux: chosen music folder
  final math.Random _random = math.Random();
  final Map<int, Future<Uint8List?>> _artworkCache = {};
  int? _currentTrackIndex;

  /// Active playback queue: the local playlist, or the YouTube list
  /// when a YouTube track is playing. [_playlist] stays the local
  /// display list so the Mon téléphone tab never mixes sources.
  List<MusicTrack> _queue = [];
  int? _queueIndex;
  MusicTrack? _currentTrack;
  bool _musicLoading = false;

  /// True between tapping a track and its audio being ready: the
  /// player shows 00:00 / --:-- instead of the previous track's
  /// stale position/duration, and seek is disabled.
  bool _musicPreparing = false;
  bool _musicLoadFailed = false;
  int _playGeneration = 0;
  final YoutubeAudioService _youtube = YoutubeAudioService();
  final YtDlpService _ytDlp = YtDlpService();
  List<MusicTrack> _downloadedTracks = [];
  bool? _ytDlpAvailable;
  bool _youtubeDownloading = false;
  double? _youtubeDownloadProgress;

  /// One offline download at a time. A second tap on the same
  /// video while its download is still running (the first tap is
  /// stale by then) awaits the same future instead of racing a
  /// second writer onto the same `.part` file.
  Future<File>? _ytDownloadFuture;
  String? _ytDownloadVideoId;
  YtDlpDownload? _downloadHandle;
  double? _downloadProgress;
  String? _downloadTitle;
  double _musicVolume = 0.8;
  bool _musicWithTimer = false;
  String? _ambientKind;
  double _ambientVolume = 0.6;
  String? _message;
  List<FocusTask> _tasks = [];

  /// Media-session handler created in main(); null only if the
  /// platform refused it, then music plays in-app without the
  /// system notification controls.
  final MusicAudioHandler? _audioHandler = musicAudioHandler;

  /// Owned by the audio handler when it exists (it must outlive
  /// this notifier for background playback); never disposed here.
  // Desktop: media_kit sends headers directly. just_audio proxy
  // rewrites googlevideo to http://127.0.0.1 and mpv fails to open
  // it (Elyanna Ghazali search result, verified live) - disable.
  late AudioPlayer _musicPlayer = _audioHandler?.player ??
      AudioPlayer(useProxyForRequestHeaders: !isDesktop);
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  void _bindMusicPlayer() {
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _playerSubs.clear();
    _playerSubs.add(_musicPlayer.positionStream.listen((pos) {
      if (pos.inSeconds != _lastMusicSecond) {
        _lastMusicSecond = pos.inSeconds;
        _emit();
      }
    }));
    _playerSubs.add(_musicPlayer.durationStream.listen((_) => _emit()));
    _playerSubs.add(_musicPlayer.playerStateStream.listen((playerState) {
      if (playerState.processingState == ProcessingState.completed) {
        nextTrack(auto: true);
      } else {
        _emit();
      }
    }));
  }

  /// A stalled googlevideo load poisons the player on every
  /// platform — libmpv on desktop, ExoPlayer on Android: every
  /// later load (even a local MP3) can then inherit the stall.
  /// Throw the player away and start clean instead of stop()-ing
  /// it. On Android the handler swaps its ExoPlayer and keeps the
  /// media session / notification; [_musicPlayer] then re-points
  /// at the fresh one and the position listeners re-bind.
  Future<void> _resetMusicPlayer() async {
    final handler = _audioHandler;
    if (handler != null) {
      await handler.resetPlayer(volume: _musicVolume);
      _musicPlayer = handler.player;
    } else {
      final old = _musicPlayer;
      // No header proxy anywhere: it stalls googlevideo on
      // Android and rewrites it to 127.0.0.1 for mpv on desktop.
      _musicPlayer = AudioPlayer(useProxyForRequestHeaders: false);
      unawaited(() async {
        try {
          await old.stop().timeout(const Duration(seconds: 2));
        } catch (_) {}
        try {
          await old.dispose();
        } catch (_) {}
      }());
    }
    _bindMusicPlayer();
    try {
      await _musicPlayer.setVolume(_musicVolume);
    } catch (_) {}
  }

  /// Diagnostic log line for YouTube playback. Stable code +
  /// video id + itag only — never the signed googlevideo URL,
  /// never raw exception text in the UI (logcat only).
  void _ytLog(String code, String videoId, {String detail = ''}) {
    debugPrint('[MonCampus][YT] code=$code video=$videoId'
        '${detail.isEmpty ? '' : ' $detail'}');
  }

  /// Loaded is not playing: wait (bounded) until the position
  /// actually advances. Returns false on stall / stale tap.
  Future<bool> _waitForMusicProgress(bool Function() stale,
      {Duration bound = const Duration(seconds: 8)}) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < bound &&
        _musicPlayer.position.inMilliseconds < 300 &&
        !stale()) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return !stale() && _musicPlayer.position.inMilliseconds >= 300;
  }

  final AudioPlayer _ambientPlayer = AudioPlayer();
  final AudioPlayer _chimePlayer = AudioPlayer();
  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  bool _notificationsReady = false;

  Timer? _ticker;
  Timer? _linuxEndTimer;
  String? _lastEngineJson;
  String? _widgetSignature;
  String? _widgetCoverPath;
  String? _widgetCoverTrackKey;
  int _lastMusicSecond = -1;
  int _lastRemainingSecond = -1;
  final List<StreamSubscription<dynamic>> _subs = [];

  static const _notificationId = 7101;
  static const _kEngine = 'pomodoro_engine'; // base, uid-scoped at use
  static const _kStats = 'pomodoro_stats'; // base, uid-scoped at use
  static const _kMatiere = 'pomodoro_matiere'; // base, uid-scoped at use
  static const _kPlaylist = 'pomodoro_playlist'; // base, uid-scoped at use
  static const _kPrefs = 'pomodoro_prefs'; // base, uid-scoped at use
  static const _kTasks = 'pomodoro_tasks'; // base, uid-scoped at use
  static const _kPhoneCache = 'pomodoro_phone_cache_v1';
  static const _musicChannel =
      MethodChannel('tn.fstsbz.moncampus/music_library');

  PomodoroNotifier(this._ref) : super(PomodoroState(stats: FocusStats())) {
    // System media controls (notification, lock screen, headset)
    // drive the same playlist logic as the in-app player.
    _audioHandler?.bind(
      onPlay: () async {
        if (!_musicPlayer.playing) await _playCurrentOrFirst();
        _emit();
      },
      onPause: () async {
        await _musicPlayer.pause();
        _emit();
      },
      onStop: _stopMusicFromNotification,
      onSkipToNext: () => nextTrack(),
      onSkipToPrevious: previousTrack,
      onShuffleChanged: (enabled) async {
        _shuffle = enabled;
        await _persist();
        _emit();
      },
      onRepeatChanged: (mode) async {
        _repeatMode = mode;
        await _persist();
        _emit();
      },
      onPlayFromId: (trackKey) async {
        final queueIndex = _queue.indexWhere((t) => t.key == trackKey);
        if (queueIndex >= 0) {
          await _playQueueAt(queueIndex);
          return;
        }
        final index = _playlist.indexWhere((t) => t.key == trackKey);
        if (index >= 0) await playTrack(index);
      },
    );
    _bindMusicPlayer();
    _subs.add(_ambientPlayer.playerStateStream.listen((_) => _emit()));
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!_loaded) return;
      final event = _engine.checkTransition(DateTime.now());
      if (event != null) {
        _onPhaseCompleted(event);
      } else if (_engine.running) {
        // Ring/time show whole seconds: rebuild at most 1x/second.
        final remaining = _engine.remainingAt(DateTime.now());
        if (remaining != _lastRemainingSecond) {
          _lastRemainingSecond = remaining;
          _emit();
        }
      }
    });
    _load();
  }

  bool get _isAr => _ref.read(localeProvider).languageCode == 'ar';

  // ------------------------------------------------------------------
  // Persistence / restore
  // ------------------------------------------------------------------

  String? _uid;

  Future<String> _scoped(SharedPreferences prefs, String base) async {
    _uid ??= _ref.read(authProvider).profile?.uid ??
        await UserScope.activeUid(prefs);
    return UserScope.key(base, _uid);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _uid = _ref.read(authProvider).profile?.uid ??
          await UserScope.activeUid(prefs);
      final engineJson = await UserScope.readMigrating(prefs, _kEngine, _uid);
      if (engineJson != null) {
        _engine = PomodoroEngine.fromJson(
            jsonDecode(engineJson) as Map<String, dynamic>);
      }
      final statsJson = await UserScope.readMigrating(prefs, _kStats, _uid);
      if (statsJson != null) {
        _stats =
            FocusStats.fromJson(jsonDecode(statsJson) as Map<String, dynamic>);
      }
      _matiere = await UserScope.readMigrating(prefs, _kMatiere, _uid);
      final playlistJson =
          await UserScope.readMigrating(prefs, _kPlaylist, _uid);
      if (playlistJson != null) {
        _pickedTracks = (jsonDecode(playlistJson) as List)
            .map((e) => MusicTrack.fromJson(e as Map<String, dynamic>))
            .where((t) => t.path.isNotEmpty)
            .toList();
      }
      // Cached phone library: instant list on reopen, no query.
      _phoneTracks = decodePhoneTrackCache(
          await UserScope.readMigrating(prefs, _kPhoneCache, _uid));
      if (_phoneTracks.isNotEmpty) {
        _libraryStatus = MusicLibraryStatus.granted;
        _libraryAsked = true;
      }
      final prefsJson = await UserScope.readMigrating(prefs, _kPrefs, _uid);
      if (prefsJson != null) {
        final map = jsonDecode(prefsJson) as Map<String, dynamic>;
        _chimeEnabled = map['chime'] != false;
        _musicVolume = (map['musicVolume'] as num?)?.toDouble() ?? 0.8;
        _ambientVolume = (map['ambientVolume'] as num?)?.toDouble() ?? 0.6;
        _musicWithTimer = map['musicWithTimer'] == true;
        _sortMode = MusicSortMode.values.firstWhere(
          (m) => m.name == map['musicSortMode'],
          orElse: () => MusicSortMode.newest,
        );
        _shuffle = map['musicShuffle'] == true;
        _repeatMode = MusicRepeatMode.values.firstWhere(
          (m) => m.name == map['musicRepeatMode'],
          orElse: () => MusicRepeatMode.off,
        );
        _manualOrder = ((map['musicManualOrder'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        _libraryAsked = map['musicLibraryAsked'] == true;
        _musicFolderPath = map['musicFolderPath'] as String?;
        if (_libraryAsked && _phoneTracks.isEmpty) {
          _libraryStatus = MusicLibraryStatus.denied;
        }
      }
      final tasksJson = await UserScope.readMigrating(prefs, _kTasks, _uid);
      if (tasksJson != null) {
        _tasks = (jsonDecode(tasksJson) as List)
            .whereType<Map<String, dynamic>>()
            .map(FocusTask.fromJson)
            .where((t) => t.id.isNotEmpty && t.title.isNotEmpty)
            .toList();
      }
      _rebuildPlaylist();
      _syncMediaModes();
      await _musicPlayer.setVolume(_musicVolume);
      await _ambientPlayer.setVolume(_ambientVolume);

      // The phase may have ended while the app was killed: count it
      // (the scheduled notification already alerted the student) and
      // leave the next phase waiting.
      final event =
          _engine.checkTransition(DateTime.now(), autoStartNext: false);
      if (event == PomodoroEvent.focusCompleted) {
        _recordFocusSession();
      }
      _loaded = true;
      if (_engine.running) {
        // Still counting: make sure the end notification is scheduled.
        await _scheduleEndNotification();
      }
      await _persist();
    } catch (_) {
      // Corrupted local data must never block the screen.
      _loaded = true;
    }
    _emit();
    _loadPhoneLibraryIfGranted();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastEngineJson = jsonEncode(_engine.toJson());
      await prefs.setString(await _scoped(prefs, _kEngine), _lastEngineJson!);
      await prefs.setString(
          await _scoped(prefs, _kStats), jsonEncode(_stats.toJson()));
      if (_matiere == null) {
        await prefs.remove(await _scoped(prefs, _kMatiere));
      } else {
        await prefs.setString(await _scoped(prefs, _kMatiere), _matiere!);
      }
      // Only picked files are persisted; phone songs are re-read from
      // MediaStore, the manual order (keys) keeps their arrangement.
      await prefs.setString(await _scoped(prefs, _kPlaylist),
          jsonEncode(_pickedTracks.map((t) => t.toJson()).toList()));
      await prefs.setString(await _scoped(prefs, _kPhoneCache),
          encodePhoneTrackCache(_phoneTracks));
      await prefs.setString(await _scoped(prefs, _kTasks),
          jsonEncode(_tasks.map((t) => t.toJson()).toList()));
      await prefs.setString(
          await _scoped(prefs, _kPrefs),
          jsonEncode({
            'chime': _chimeEnabled,
            'musicVolume': _musicVolume,
            'ambientVolume': _ambientVolume,
            'musicWithTimer': _musicWithTimer,
            'musicSortMode': _sortMode.name,
            'musicShuffle': _shuffle,
            'musicRepeatMode': _repeatMode.name,
            'musicManualOrder': _manualOrder,
            'musicLibraryAsked': _libraryAsked,
            'musicFolderPath': _musicFolderPath,
          }));
    } catch (_) {
      // Persistence is best-effort; the timer keeps working in memory.
    }
  }

  /// The Focus widget button toggles the persisted engine from a
  /// background isolate; pick that change up when the app resumes.
  Future<void> reloadEngineFromPrefs() async {
    if (!_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(await _scoped(prefs, _kEngine));
      if (raw == null || raw == _lastEngineJson) return;
      _lastEngineJson = raw;
      _engine =
          PomodoroEngine.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      _matiere = prefs.getString(await _scoped(prefs, _kMatiere));
      if (_engine.running) {
        await _scheduleEndNotification();
      } else {
        await _cancelEndNotification();
      }
      _emit();
    } catch (_) {}
  }

  void _syncFocusWidget() {
    final track = state.currentTrack;
    final signature =
        '${_engine.running}|${_engine.phase.name}|$_matiere|${track?.key}|${_musicPlayer.playing}|$_widgetCoverPath';
    if (signature == _widgetSignature) return;
    _widgetSignature = signature;
    HomeWidgets.syncFocus(
      running: _engine.running,
      phase: _engine.phase,
      remainingSeconds: _engine.remainingAt(DateTime.now()),
      matiere: _matiere,
      musicTitle: track?.name,
      musicArtist: track?.artist,
      musicPlaying: _musicPlayer.playing,
      musicCoverPath: track != null && track.key == _widgetCoverTrackKey
          ? _widgetCoverPath
          : null,
    );
  }

  void _emit() {
    if (!mounted) return;
    state = PomodoroState(
      loaded: _loaded,
      phase: _engine.phase,
      running: _engine.running,
      remainingSeconds: _engine.remainingAt(DateTime.now()),
      totalSeconds: _engine.totalSeconds,
      completedInCycle: _engine.completedInCycle,
      config: _engine.config,
      matiere: _matiere,
      stats: _stats,
      chimeEnabled: _chimeEnabled,
      exactAlarmGranted: _exactAlarmGranted,
      playlist: List.unmodifiable(_playlist),
      sortMode: _sortMode,
      shuffle: _shuffle,
      repeatMode: _repeatMode,
      libraryStatus: _libraryStatus,
      phoneTrackCount: _phoneTracks.length,
      currentTrackIndex: _currentTrackIndex,
      currentTrack: _currentTrack,
      musicLoading: _musicLoading,
      musicLoadFailed: _musicLoadFailed,
      musicPlaying: _musicPlayer.playing,
      musicPosition: _musicPreparing ? Duration.zero : _musicPlayer.position,
      musicDuration: _musicPreparing
          ? Duration.zero
          : (_musicPlayer.duration ?? Duration.zero),
      musicVolume: _musicVolume,
      musicWithTimer: _musicWithTimer,
      ambientKind: _ambientKind,
      ambientPlaying: _ambientPlayer.playing,
      ambientVolume: _ambientVolume,
      message: _message,
      queue: List.unmodifiable(_queue),
      queueIndex: _queueIndex,
      tasks: List.unmodifiable(_tasks),
      youtubeDownloading: _youtubeDownloading,
      youtubeDownloadProgress: _youtubeDownloadProgress,
      ytDlpAvailable: _ytDlpAvailable,
      ytDlpDownloading: _downloadHandle != null,
      ytDlpProgress: _downloadProgress,
      ytDlpDownloadTitle: _downloadTitle,
    );
    _syncFocusWidget();
  }

  void clearMessage() {
    _message = null;
    _emit();
  }

  // ------------------------------------------------------------------
  // Timer controls
  // ------------------------------------------------------------------

  Future<void> start() async {
    _engine.start(DateTime.now());
    await _ensureNotificationPermission();
    await _scheduleEndNotification();
    if (_engine.phase == PomodoroPhase.focus && _musicWithTimer) {
      await _playCurrentOrFirst();
    }
    await _persist();
    _emit();
  }

  Future<void> pause() async {
    _engine.pause(DateTime.now());
    await _cancelEndNotification();
    await _persist();
    _emit();
  }

  Future<void> reset() async {
    _engine.reset();
    await _cancelEndNotification();
    await _persist();
    _emit();
  }

  Future<void> skip() async {
    _engine.skip(DateTime.now());
    if (_engine.running) {
      await _scheduleEndNotification();
    } else {
      await _cancelEndNotification();
    }
    if (_musicWithTimer) {
      if (_engine.phase == PomodoroPhase.focus && _engine.running) {
        await _playCurrentOrFirst();
      } else if (_engine.phase != PomodoroPhase.focus) {
        await _musicPlayer.pause();
      }
    }
    await _persist();
    _emit();
  }

  /// Apply a preset / custom durations. Resets to a fresh focus
  /// phase so the ring and dots always match the chosen preset.
  Future<void> applyConfig(PomodoroConfig config) async {
    _engine.setConfig(config);
    _engine.reset();
    await _cancelEndNotification();
    await _persist();
    _emit();
  }

  void setMatiere(String? matiere) {
    _matiere =
        (matiere == null || matiere.trim().isEmpty) ? null : matiere.trim();
    _persist();
    _emit();
  }

  void setChimeEnabled(bool enabled) {
    _chimeEnabled = enabled;
    _persist();
    _emit();
  }

  void _recordFocusSession() {
    _stats.record(
      date: DateTime.now(),
      minutes: _engine.config.focusMinutes,
      matiere: _matiere,
    );
  }

  Future<void> _onPhaseCompleted(PomodoroEvent event) async {
    if (event == PomodoroEvent.focusCompleted) {
      _recordFocusSession();
      if (_musicWithTimer) await _musicPlayer.pause();
    } else if (_musicWithTimer && _engine.running) {
      // Break over, focus auto-started: music resumes.
      await _playCurrentOrFirst();
    }
    HapticFeedback.heavyImpact();
    if (_chimeEnabled) {
      try {
        await _setBundledAsset(_chimePlayer, 'assets/audio/chime.ogg');
        await _chimePlayer.play();
      } catch (_) {
        // The notification + vibration still alert the student.
      }
    }
    if (_engine.running) {
      await _scheduleEndNotification();
    } else {
      await _cancelEndNotification();
    }
    await _persist();
    _emit();
  }

  // ------------------------------------------------------------------
  // Local notifications (the background mechanism)
  // ------------------------------------------------------------------

  Future<void> _ensureNotifications() async {
    if (_notificationsReady) return;
    tz_data.initializeTimeZones();
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        linux: LinuxInitializationSettings(
          defaultActionName: 'Ouvrir Mon Campus',
        ),
      ),
    );
    _notificationsReady = true;
  }

  Future<void> _ensureNotificationPermission() async {
    if (isDesktop) {
      _exactAlarmGranted = true; // libnotify needs no permission
      return;
    }
    try {
      await _ensureNotifications();
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      _exactAlarmGranted =
          await android?.canScheduleExactNotifications() ?? false;
    } catch (_) {
      _exactAlarmGranted = false;
    }
  }

  /// Opens the system exact-alarm settings (student action from UI).
  Future<void> requestExactAlarmPermission() async {
    if (isDesktop) return;
    try {
      await _ensureNotifications();
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestExactAlarmsPermission();
      _exactAlarmGranted =
          await android?.canScheduleExactNotifications() ?? false;
      if (_engine.running) await _scheduleEndNotification();
    } catch (_) {
      // Friendly state stays: inexact scheduling still works.
    }
    _emit();
  }

  Future<void> _scheduleEndNotification() async {
    final endTime = _engine.endTime;
    if (!_engine.running || endTime == null) return;
    try {
      await _ensureNotifications();
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      _exactAlarmGranted ??=
          await android?.canScheduleExactNotifications() ?? false;
      final isAr = _isAr;
      final (title, body) = switch (_engine.phase) {
        PomodoroPhase.focus => (
            isAr ? 'كملت جلسة التركيز 🎉' : 'Session de focus terminée 🎉',
            isAr
                ? 'برافو! خوذ pause وارتاح شوية.'
                : 'Bravo ! Prends une pause, tu l\'as méritée.',
          ),
        PomodoroPhase.shortBreak => (
            isAr ? 'كملت الـ pause' : 'Pause terminée',
            isAr
                ? 'يلا، نرجعو للتركيز 💪'
                : 'Allez, on repart pour une session de focus 💪',
          ),
        PomodoroPhase.longBreak => (
            isAr ? 'كملت الـ pause الطويلة' : 'Longue pause terminée',
            isAr
                ? 'دورة جديدة تبدا، يلا نركزو 💪'
                : 'Nouveau cycle, on se concentre 💪',
          ),
      };
      if (isDesktop) {
        // flutter_local_notifications has no zonedSchedule on Linux:
        // an in-app timer fires the libnotify notification at the
        // phase end (the app is open on desktop anyway).
        _linuxEndTimer?.cancel();
        final delay = endTime.difference(DateTime.now());
        _linuxEndTimer =
            Timer(delay.isNegative ? Duration.zero : delay, () async {
          try {
            await _ensureNotifications();
            await _notifications.show(
              id: _notificationId,
              title: title,
              body: body,
              notificationDetails: const NotificationDetails(
                linux: LinuxNotificationDetails(
                  urgency: LinuxNotificationUrgency.critical,
                ),
              ),
              payload: 'pomodoro',
            );
          } catch (_) {}
        });
        return;
      }
      await _notifications.zonedSchedule(
        id: _notificationId,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(endTime, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'pomodoro',
            isAr ? 'التركيز (Pomodoro)' : 'Focus (Pomodoro)',
            channelDescription: isAr
                ? 'تنبيه في نهاية جلسة التركيز أو الـ pause'
                : 'Alerte à la fin d\'une session de focus ou d\'une pause',
            importance: Importance.max,
            priority: Priority.high,
            enableVibration: true,
          ),
        ),
        androidScheduleMode: (_exactAlarmGranted ?? false)
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'pomodoro',
      );
    } catch (_) {
      // If scheduling fails the in-app timer + chime still work.
    }
  }

  Future<void> _cancelEndNotification() async {
    _linuxEndTimer?.cancel();
    try {
      await _ensureNotifications();
      await _notifications.cancel(id: _notificationId);
    } catch (_) {}
  }

  // ------------------------------------------------------------------
  // Ma musique
  // ------------------------------------------------------------------

  /// Rebuilds the display/queue order from phone + picked songs,
  /// keeping the currently playing song selected.
  void _rebuildPlaylist() {
    final currentKey = (_currentTrackIndex != null &&
            _currentTrackIndex! >= 0 &&
            _currentTrackIndex! < _playlist.length)
        ? _playlist[_currentTrackIndex!].key
        : null;
    final seen = <String>{};
    final all = <MusicTrack>[
      for (final t in [..._downloadedTracks, ..._phoneTracks, ..._pickedTracks])
        if (seen.add(t.key)) t,
    ];
    _playlist = sortMusicTracks(all, _sortMode, _manualOrder);
    _currentTrackIndex = currentKey == null
        ? null
        : _playlist.indexWhere((t) => t.key == currentKey);
    if (_currentTrackIndex != null && _currentTrackIndex! < 0) {
      _currentTrackIndex = null;
    }
    // Keep the active queue pointing at the same local order.
    if (_currentTrack != null && !_currentTrack!.isYoutube) {
      _queue = List.of(_playlist);
      _queueIndex = _currentTrackIndex;
    }
  }

  Future<void> _loadPhoneLibraryIfGranted() async {
    if (isDesktop) {
      if (isDesktop) {
        _ytDlpAvailable = await _ytDlp.isAvailable();
        await _scanDownloads();
      }
      final folder = _musicFolderPath;
      if (folder != null && folder.isNotEmpty) {
        await _scanMusicFolder(folder);
      }
      _rebuildPlaylist();
      _emit();
      return;
    }
    // Offline YouTube downloads are app storage, not MediaStore:
    // they show (with the YouTube badge) even without the phone
    // library permission, and play with no connection at all.
    await _scanAndroidYoutubeDownloads();
    _emit();
    try {
      final granted =
          await _musicChannel.invokeMethod<bool>('hasPermission') ?? false;
      if (granted && _phoneTracks.isEmpty) {
        // First load only; afterwards the cache carries the list
        // and the refresh button re-reads the phone on demand.
        await _queryPhoneLibrary();
      } else if (!granted && _phoneTracks.isNotEmpty) {
        _phoneTracks = [];
        _libraryStatus = MusicLibraryStatus.denied;
        _rebuildPlaylist();
        _emit();
        await _persist();
      }
    } catch (_) {
      // No channel (tests / other platform): picked files still work.
    }
  }

  /// Friendly permission flow: called from the « اسمح » button only,
  /// never automatically on opening the page.
  /// Linux: pick a music folder once, scan it recursively
  /// (mp3/m4a/flac/ogg/wav/aac/opus). Same list/sort/manual order
  /// as the phone library; files stay where they are (no copy).
  Future<void> _scanMusicFolder(String folder) async {
    _libraryStatus = MusicLibraryStatus.loading;
    _emit();
    const extensions = {
      '.mp3',
      '.m4a',
      '.flac',
      '.ogg',
      '.wav',
      '.aac',
      '.opus'
    };
    final tracks = <MusicTrack>[];
    try {
      final dir = Directory(folder);
      if (await dir.exists()) {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final lower = entity.path.toLowerCase();
          if (!extensions.any(lower.endsWith)) continue;
          final name = entity.uri.pathSegments.last;
          DateTime modified;
          try {
            modified = (await entity.stat()).modified;
          } catch (_) {
            modified = DateTime.now();
          }
          tracks.add(MusicTrack(
            path: entity.path,
            name: name.replaceAll(
                RegExp(r'\.(mp3|m4a|flac|ogg|wav|aac|opus)$',
                    caseSensitive: false),
                ''),
            dateAddedSeconds: modified.millisecondsSinceEpoch ~/ 1000,
            source: 'folder',
            relativePath: entity.parent.path,
          ));
          if (tracks.length >= 2000) break; // stay lite
        }
      }
      _phoneTracks = tracks;
      _libraryStatus = MusicLibraryStatus.granted;
    } catch (_) {
      _libraryStatus = MusicLibraryStatus.denied;
    }
    _rebuildPlaylist();
  }

  /// Linux: audio downloaded from YouTube via yt-dlp lives in
  /// ~/Documents/MonCampus/Musique and joins the local list with
  /// a YouTube badge (source 'youtube-download').
  Future<void> _scanDownloads() async {
    final dir = Directory(YtDlpService.downloadDirectory());
    final tracks = <MusicTrack>[];
    try {
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final lower = entity.path.toLowerCase();
          if (!lower.endsWith('.m4a') && !lower.endsWith('.mp3')) continue;
          final name = entity.uri.pathSegments.last;
          DateTime modified;
          try {
            modified = (await entity.stat()).modified;
          } catch (_) {
            modified = DateTime.now();
          }
          tracks.add(MusicTrack(
            path: entity.path,
            name: name.replaceAll(
                RegExp(r'\s*\[[A-Za-z0-9_-]{11}\]\.(m4a|mp3)$',
                    caseSensitive: false),
                ''),
            album: 'YouTube',
            dateAddedSeconds: modified.millisecondsSinceEpoch ~/ 1000,
            source: 'youtube-download',
            relativePath: dir.path,
          ));
        }
      }
    } catch (_) {}
    _downloadedTracks = tracks;
    _rebuildPlaylist();
  }

  // ------------------------------------------------------------------
  // Android offline YouTube downloads (download-then-play fallback)
  // ------------------------------------------------------------------

  /// App-storage folder for offline YouTube M4A files, scoped to
  /// the signed-in account like every other personal store, so
  /// one student's downloads never appear in another's list.
  Future<Directory> _youtubeDownloadsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final scope = (_uid == null || _uid!.isEmpty) ? 'device' : _uid!;
    return Directory('${docs.path}/youtube_downloads/$scope');
  }

  Future<File> _youtubeOfflineFile(String videoId) async {
    final dir = await _youtubeDownloadsDir();
    return File('${dir.path}/${youtubeOfflineFileName(videoId)}');
  }

  /// The offline copy for [videoId] when it exists and is big
  /// enough to be real audio; null otherwise. A leftover `.part`
  /// is never playable — only the renamed `.m4a` counts.
  Future<File?> _existingYoutubeOffline(String videoId) async {
    try {
      final file = await _youtubeOfflineFile(videoId);
      if (await file.exists() &&
          await file.length() >= youtubeDownloadMinBytes) {
        return file;
      }
    } catch (_) {}
    return null;
  }

  MusicTrack _offlineTrack(File file, YoutubeOfflineMetadata meta) =>
      MusicTrack(
        path: file.path,
        name:
            meta.title.trim().isEmpty ? 'YouTube ${meta.videoId}' : meta.title,
        artist: meta.channel,
        album: 'YouTube',
        durationMs: meta.durationMs,
        dateAddedSeconds: meta.downloadedAtSeconds,
        source: 'youtube-download',
        artworkUrl: meta.artworkUrl.isNotEmpty
            ? meta.artworkUrl
            : 'https://i.ytimg.com/vi/${meta.videoId}/hqdefault.jpg',
      );

  /// Scans the offline folder into the local list (YouTube badge,
  /// delete removes file + sidecar — see [removeTrack]). Orphan
  /// `.part` files from a killed download are cleaned here; a
  /// `.m4a` without a readable sidecar still lists by video id
  /// rather than vanishing.
  Future<void> _scanAndroidYoutubeDownloads() async {
    if (isDesktop) return;
    final tracks = <MusicTrack>[];
    try {
      final dir = await _youtubeDownloadsDir();
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final name = entity.uri.pathSegments.last;
          if (name.endsWith('.m4a.part')) {
            // Orphan from an interrupted download: never playable.
            // (Never touch the .part of a download running now.)
            if (_youtubeDownloading) continue;
            try {
              await entity.delete();
            } catch (_) {}
            continue;
          }
          if (!name.endsWith('.m4a')) continue;
          final videoId = name.substring(0, name.length - 4);
          if (parseYouTubeVideoId(videoId) != videoId) continue;
          if (await entity.length() < youtubeDownloadMinBytes) continue;
          YoutubeOfflineMetadata? meta;
          try {
            final sidecar =
                File('${dir.path}/${youtubeOfflineSidecarName(videoId)}');
            if (await sidecar.exists()) {
              meta = YoutubeOfflineMetadata.fromJson(
                  jsonDecode(await sidecar.readAsString()));
            }
          } catch (_) {}
          meta ??= YoutubeOfflineMetadata(
            videoId: videoId,
            title: 'YouTube $videoId',
            downloadedAtSeconds:
                (await entity.stat()).modified.millisecondsSinceEpoch ~/ 1000,
          );
          tracks.add(_offlineTrack(entity, meta));
        }
      }
    } catch (_) {}
    _downloadedTracks = tracks;
    _rebuildPlaylist();
  }

  /// Persists [meta] beside the downloaded file and refreshes the
  /// local list so the offline row (badge + delete) is there as
  /// soon as playback starts.
  Future<void> _registerYoutubeOffline(
      File file, YoutubeOfflineMetadata meta) async {
    try {
      final dir = await _youtubeDownloadsDir();
      await File('${dir.path}/${youtubeOfflineSidecarName(meta.videoId)}')
          .writeAsString(jsonEncode(meta.toJson()), flush: true);
    } catch (_) {}
    _downloadedTracks = [
      for (final t in _downloadedTracks)
        if (t.path != file.path) t,
      _offlineTrack(file, meta),
    ];
    _rebuildPlaylist();
  }

  /// Downloads the itag 140 M4A for [track] into app storage,
  /// serialised through [_ytDownloadFuture]. Progress only emits
  /// while this tap is still the current one.
  Future<File> _downloadYoutubeOffline(
    MusicTrack track,
    YoutubeResolvedAudio resolved,
    YoutubeStreamCandidate m4a, {
    required bool Function() stale,
  }) async {
    final inFlight = _ytDownloadFuture;
    if (inFlight != null) {
      if (_ytDownloadVideoId == track.path) return inFlight;
      // A different video is downloading: wait for it (bounded by
      // the download's own idle timeout) rather than competing
      // for bandwidth and the progress UI.
      try {
        await inFlight;
      } catch (_) {}
      if (stale()) {
        throw const YoutubeAudioException(YoutubeAudioError.extractionFailed);
      }
    }
    final destination = await _youtubeOfflineFile(track.path);
    final future = downloadYoutubeM4a(
      candidate: m4a,
      destination: destination,
      onDiagnostic: (code) => _ytLog(code, track.path),
      onProgress: (progress) {
        if (stale()) return;
        if (_youtubeDownloadProgress == null ||
            (progress - _youtubeDownloadProgress!).abs() >= 0.01 ||
            progress >= 1) {
          _youtubeDownloadProgress = progress;
          _emit();
        }
      },
    );
    _ytDownloadFuture = future;
    _ytDownloadVideoId = track.path;
    unawaited(future.then((_) {
      if (identical(_ytDownloadFuture, future)) {
        _ytDownloadFuture = null;
        _ytDownloadVideoId = null;
      }
    }, onError: (Object _) {
      if (identical(_ytDownloadFuture, future)) {
        _ytDownloadFuture = null;
        _ytDownloadVideoId = null;
      }
    }));
    return future;
  }

  /// Linux: download a YouTube URL's audio (M4A, or MP3 when
  /// [mp3]) with progress + cancel; it appears in the local list.
  Future<void> downloadYouTubeAudio(String urlOrId, {required bool mp3}) async {
    if (!isDesktop || _downloadHandle != null) return;
    final id = parseYouTubeVideoId(urlOrId);
    if (id == null) {
      _message = _isAr
          ? 'الرابط هذا موش رابط YouTube صحيح.'
          : "Ce lien n'est pas un lien YouTube valide.";
      _emit();
      return;
    }
    final url = 'https://www.youtube.com/watch?v=$id';
    final handle = YtDlpDownload();
    _downloadHandle = handle;
    _downloadProgress = 0;
    _downloadTitle = null;
    _emit();
    try {
      final info = await _ytDlp.resolve(url);
      _downloadTitle = info.title;
      _emit();
      await _ytDlp.download(
        url,
        YtDlpService.downloadDirectory(),
        mp3: mp3,
        handle: handle,
        onProgress: (progress) {
          if (_downloadProgress == null ||
              (progress - _downloadProgress!).abs() >= 0.01 ||
              progress >= 1) {
            _downloadProgress = progress;
            _emit();
          }
        },
      );
      await _scanDownloads();
      _message = _isAr
          ? 'تنزّلت « ${info.title} »، تلقاها في قائمة الموسيقى المحلية.'
          : '« ${info.title} » téléchargé, il est dans ta musique locale.';
    } on YtDlpException catch (e) {
      _message = switch (e.kind) {
        YtDlpError.missing => _isAr
            ? 'yt-dlp موش مركّب. ركّبو بـ: ${YtDlpService.installCommand}'
            : "yt-dlp n'est pas installé. Installe-le : ${YtDlpService.installCommand}",
        YtDlpError.cancelled =>
          _isAr ? 'توقّف التنزيل.' : 'Téléchargement annulé.',
        YtDlpError.failed => _isAr
            ? 'ما نجمناش ننزّلو الصوت، تحقق من الرابط والـ connexion.'
            : "Impossible de télécharger l'audio, vérifie le lien et la connexion.",
      };
      if (e.kind == YtDlpError.missing) _ytDlpAvailable = false;
    } catch (_) {
      _message = _isAr
          ? 'ما نجمناش ننزّلو الصوت، جرّب مرة أخرى.'
          : "Impossible de télécharger l'audio, réessaie.";
    } finally {
      _downloadHandle = null;
      _downloadProgress = null;
      _downloadTitle = null;
      _emit();
    }
  }

  void cancelYouTubeDownload() => _downloadHandle?.cancel();

  Future<void> requestPhoneLibrary() async {
    if (isDesktop) {
      try {
        final folder = await FilePicker.platform.getDirectoryPath(
          dialogTitle:
              _isAr ? 'اختار مجلّد الموسيقى' : 'Choisis ton dossier musique',
        );
        if (folder == null) {
          if (_musicFolderPath == null) {
            _libraryStatus = MusicLibraryStatus.denied;
          }
          _emit();
          return;
        }
        _musicFolderPath = folder;
        _libraryAsked = true;
        await _scanMusicFolder(folder);
        if (_phoneTracks.isEmpty) {
          _message = _isAr
              ? 'ما لقينا حتى أغنية في المجلّد هذا، جرّب مجلّد آخر.'
              : 'Aucun morceau dans ce dossier, essaie-en un autre.';
        }
      } catch (_) {
        _libraryStatus = MusicLibraryStatus.denied;
        _message = _isAr
            ? 'ما نجمناش نقراو المجلّد، جرّب مرة أخرى.'
            : 'Impossible de lire ce dossier, réessaie.';
      }
      await _persist();
      _emit();
      return;
    }
    _libraryStatus = MusicLibraryStatus.loading;
    _emit();
    try {
      final granted =
          await _musicChannel.invokeMethod<bool>('requestPermission') ?? false;
      _libraryAsked = true;
      if (granted) {
        await _queryPhoneLibrary();
      } else {
        _libraryStatus = MusicLibraryStatus.denied;
        _message = _isAr
            ? 'بلا إذن ما نجموش نشوفو أغاني التليفون، أما تنجم تزيد ملفات بيدك.'
            : 'Sans autorisation on ne voit pas la musique du téléphone, mais tu peux ajouter des fichiers toi-même.';
      }
    } catch (_) {
      _libraryStatus = MusicLibraryStatus.denied;
      _message = _isAr
          ? 'ما نجمناش نقراو مكتبة التليفون، جرّب تزيد ملفات بيدك.'
          : 'Impossible de lire la bibliothèque du téléphone, ajoute des fichiers toi-même.';
    }
    await _persist();
    _emit();
  }

  Future<void> refreshPhoneLibrary() async {
    if (isDesktop) {
      final folder = _musicFolderPath;
      if (folder == null || folder.isEmpty) {
        await requestPhoneLibrary();
        return;
      }
      await _scanMusicFolder(folder);
      _emit();
      return;
    }
    await _scanAndroidYoutubeDownloads();
    if (_libraryStatus != MusicLibraryStatus.granted) {
      await requestPhoneLibrary();
      return;
    }
    await _queryPhoneLibrary();
    _emit();
  }

  Future<void> _queryPhoneLibrary() async {
    _libraryStatus = MusicLibraryStatus.loading;
    _emit();
    final rows =
        await _musicChannel.invokeListMethod<dynamic>('querySongs') ?? const [];
    _phoneTracks = excludeSystemAudioTracks(rows
        .whereType<Map<dynamic, dynamic>>()
        .map(MusicTrack.fromPhoneMap)
        .where((t) => t.path.isNotEmpty)
        .toList());
    _libraryStatus = MusicLibraryStatus.granted;
    _rebuildPlaylist();
    await _persist();
  }

  /// Album artwork bytes for a phone song, null when it has none.
  Future<Uint8List?> trackArtwork(MusicTrack track) async {
    if (!track.isPhone || track.mediaId == null) return null;
    // Cached: rows rebuild often (position stream), the channel
    // must not be hit again for the same song.
    // Cap the cache: 600 songs must not pin 600 album arts in RAM.
    if (_artworkCache.length > 80 &&
        !_artworkCache.containsKey(track.mediaId)) {
      _artworkCache.remove(_artworkCache.keys.first);
    }
    return _artworkCache.putIfAbsent(track.mediaId!, () async {
      try {
        return await _musicChannel
            .invokeMethod<Uint8List>('artwork', {'id': track.mediaId});
      } catch (_) {
        return null;
      }
    });
  }

  void setSortMode(MusicSortMode mode) {
    if (mode == MusicSortMode.manual && _manualOrder.isEmpty) {
      // Start « ترتيبي » from what the student currently sees.
      _manualOrder = _playlist.map((t) => t.key).toList();
    }
    _sortMode = mode;
    _rebuildPlaylist();
    _persist();
    _emit();
  }

  /// Drag reorder (manual mode). The new order is persisted by track
  /// key, so A-Z / newest never erase it.
  void reorderTrack(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _playlist.length) return;
    // onReorderItem already adjusts newIndex for the removed item.
    final target = newIndex.clamp(0, _playlist.length - 1);
    if (target == oldIndex) return;
    final currentKey = (_currentTrackIndex != null &&
            _currentTrackIndex! >= 0 &&
            _currentTrackIndex! < _playlist.length)
        ? _playlist[_currentTrackIndex!].key
        : null;
    final moved = _playlist.removeAt(oldIndex);
    _playlist.insert(target, moved);
    _manualOrder = _playlist.map((t) => t.key).toList();
    _sortMode = MusicSortMode.manual;
    _currentTrackIndex = currentKey == null
        ? null
        : _playlist.indexWhere((t) => t.key == currentKey);
    if (_currentTrack != null && !_currentTrack!.isYoutube) {
      _queue = List.of(_playlist);
      _queueIndex = _currentTrackIndex;
    }
    _persist();
    _emit();
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    _syncMediaModes();
    _persist();
    _emit();
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      MusicRepeatMode.off => MusicRepeatMode.all,
      MusicRepeatMode.all => MusicRepeatMode.one,
      MusicRepeatMode.one => MusicRepeatMode.off,
    };
    _syncMediaModes();
    _persist();
    _emit();
  }

  Future<void> pickMusicFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty) return;
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/pomodoro_music');
      if (!await dir.exists()) await dir.create(recursive: true);
      var added = 0;
      for (final file in result.files) {
        final sourcePath = file.path;
        if (sourcePath == null) continue;
        final stamp = DateTime.now().millisecondsSinceEpoch;
        final dest =
            File('${dir.path}/${stamp}_$added.${_extension(file.name)}');
        try {
          await File(sourcePath).copy(dest.path);
        } catch (_) {
          continue;
        }
        final track = MusicTrack(
          path: dest.path,
          name: file.name.replaceAll(
              RegExp(r'\.(mp3|m4a|aac|wav|ogg|flac)$', caseSensitive: false),
              ''),
          dateAddedSeconds: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        );
        _pickedTracks.add(track);
        if (!_manualOrder.contains(track.key)) {
          _manualOrder.add(track.key);
        }
        added += 1;
      }
      if (added == 0) {
        _message = _isAr
            ? 'ما نجمناش نزيدو الملفات هاذم، جرّب ملفات أخرى.'
            : 'Impossible d\'ajouter ces fichiers, essaie-en d\'autres.';
      }
    } catch (_) {
      _message = _isAr
          ? 'صارت مشكلة صغيرة، عاود جرّب.'
          : 'Petit souci, réessaie dans un instant.';
    }
    _rebuildPlaylist();
    await _persist();
    _emit();
  }

  String _extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot >= 0 ? name.substring(dot + 1).toLowerCase() : 'mp3';
  }

  void _syncMediaModes() {
    _audioHandler?.updateModes(shuffle: _shuffle, repeatMode: _repeatMode);
  }

  /// Stop button in the media notification: playback ends and the
  /// notification goes away; the playlist itself is untouched.
  /// Stop button in the media notification: playback ends and the
  /// notification goes away; the playlist itself is untouched.
  Future<void> _stopMusicFromNotification() async {
    await _musicPlayer.stop();
    _currentTrackIndex = null;
    _queue = [];
    _queueIndex = null;
    _currentTrack = null;
    _musicLoading = false;
    _musicLoadFailed = false;
    _audioHandler?.clearTrack();
    _emit();
  }

  /// Attaches artwork to the media notification / home widget
  /// without delaying playback. Local songs: MediaStore bytes cached
  /// to a small file. YouTube: the thumbnail is downloaded once to
  /// the same cache (the notification itself uses the remote URL).
  Future<void> _attachNotificationArtwork(MusicTrack track) async {
    try {
      final temp = await getTemporaryDirectory();
      final dir = Directory('${temp.path}/mon_campus_media_art');
      if (!await dir.exists()) await dir.create(recursive: true);
      if (track.isYoutube) {
        final file = File('${dir.path}/yt_${track.path}.jpg');
        if (!await file.exists()) {
          final client = HttpClient();
          try {
            final request = await client.getUrl(Uri.parse(track.artworkUrl));
            final response = await request.close();
            if (response.statusCode != 200) return;
            await response.pipe(file.openWrite());
          } finally {
            client.close();
          }
        }
        if (_currentTrack?.key != track.key) return;
        _widgetCoverPath = file.path;
        _widgetCoverTrackKey = track.key;
        _widgetSignature = null;
        _syncFocusWidget();
        return;
      }
      final bytes = await trackArtwork(track);
      if (bytes == null || bytes.isEmpty || track.mediaId == null) return;
      if (_currentTrack?.key != track.key) return;
      final file = File('${dir.path}/${track.mediaId}.jpg');
      if (!await file.exists() || await file.length() != bytes.length) {
        await file.writeAsBytes(bytes, flush: false);
      }
      _audioHandler?.updateArtwork(track.key, file.uri);
      _widgetCoverPath = file.path;
      _widgetCoverTrackKey = track.key;
      _widgetSignature = null;
      _syncFocusWidget();
    } catch (_) {
      // No artwork in the notification is fine; music keeps playing.
    }
  }

  /// Plays a local playlist entry (Mon téléphone tab).
  Future<void> playTrack(int index) async {
    if (index < 0 || index >= _playlist.length) return;
    _queue = List.of(_playlist);
    await _playQueueAt(index);
  }

  /// Plays [tracks] as the active queue from [index] — the YouTube
  /// list or search results. Next/previous/shuffle/repeat and the
  /// Pomodoro music toggle then drive this queue exactly like the
  /// local one, in background through the media session.
  Future<void> playYouTubeQueue(List<MusicTrack> tracks, int index) async {
    if (tracks.isEmpty || index < 0 || index >= tracks.length) return;
    _queue = List.of(tracks);
    await _playQueueAt(index);
  }

  /// Plays the active queue entry [index] (queue panel tap).
  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    if (index == _queueIndex && _currentTrack != null) {
      await toggleMusic();
      return;
    }
    await _playQueueAt(index);
  }

  /// Drag-drop reorder of the active queue. For a local queue the
  /// new order becomes the manual playlist order (persisted, like
  /// [reorderTrack]); a YouTube queue is session-only and never
  /// rewrites the student's saved YouTube list.
  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    // onReorderItem already adjusts newIndex for the removed item.
    final target = newIndex.clamp(0, _queue.length - 1);
    if (target == oldIndex) return;
    final currentKey = _currentTrack?.key;
    final moved = _queue.removeAt(oldIndex);
    _queue.insert(target, moved);
    _queueIndex = currentKey == null
        ? null
        : _queue.indexWhere((t) => t.key == currentKey);
    if (_queueIndex != null && _queueIndex! < 0) _queueIndex = null;
    final isLocalQueue = _queue.every((t) => !t.isYoutube) &&
        _queue.length == _playlist.length &&
        _queue
            .map((t) => t.key)
            .toSet()
            .containsAll(_playlist.map((t) => t.key));
    if (isLocalQueue) {
      _playlist = List.of(_queue);
      _manualOrder = _playlist.map((t) => t.key).toList();
      _sortMode = MusicSortMode.manual;
      _currentTrackIndex = currentKey == null
          ? null
          : _playlist.indexWhere((t) => t.key == currentKey);
      _persist();
    }
    _emit();
  }

  // ------------------------------------------------------------------
  // Session tasks (desktop Focus column)
  // ------------------------------------------------------------------

  void addTask(String title) {
    final name = title.trim();
    if (name.isEmpty) return;
    _tasks = [
      ..._tasks,
      FocusTask(
          id: DateTime.now().microsecondsSinceEpoch.toString(), title: name),
    ];
    _persist();
    _emit();
  }

  void toggleTask(String id) {
    _tasks = [
      for (final t in _tasks) t.id == id ? t.copyWith(done: !t.done) : t,
    ];
    _persist();
    _emit();
  }

  void removeTask(String id) {
    _tasks = _tasks.where((t) => t.id != id).toList();
    _persist();
    _emit();
  }

  void clearDoneTasks() {
    _tasks = _tasks.where((t) => !t.done).toList();
    _persist();
    _emit();
  }

  /// Real YouTube search (no API key), for the Musique tab.
  Future<List<YoutubeSearchResult>> searchYouTube(String query) =>
      _youtube.search(query);

  Future<void> _playQueueAt(int index,
      {bool auto = false, int skips = 0}) async {
    if (index < 0 || index >= _queue.length) return;
    // Latest tap wins: without this, overlapping loads (tap Mix,
    // tap another, retry) stop() each other and the player stays
    // in 'Preparation' forever (desktop, 2026-12-21).
    final generation = ++_playGeneration;
    bool stale() => generation != _playGeneration;
    // This tap owns the loading/download flags now; a stale
    // attempt must not leave its download state on this track.
    _youtubeDownloading = false;
    _youtubeDownloadProgress = null;
    var track = _queue[index];
    if (!track.isPhone &&
        !track.isYoutube &&
        !await File(track.path).exists()) {
      // Missing picked file: drop it gracefully instead of crashing.
      _pickedTracks.removeWhere((t) => t.key == track.key);
      _downloadedTracks.removeWhere((t) => t.key == track.key);
      _manualOrder.remove(track.key);
      _rebuildPlaylist();
      _message = _isAr
          ? 'الملف « ${track.name} » ما عادش موجود، نحّيناه من القائمة.'
          : 'Le fichier « ${track.name} » est introuvable, on l\'a retiré de la liste.';
      await _persist();
      _emit();
      return;
    }
    _queueIndex = index;
    _currentTrack = track;
    _currentTrackIndex = track.isYoutube
        ? null
        : _playlist.indexWhere((t) => t.key == track.key);
    if (_currentTrackIndex != null && _currentTrackIndex! < 0) {
      _currentTrackIndex = null;
    }
    _musicLoadFailed = false;
    _musicLoading = false;
    _musicPreparing = true;
    _emit();
    try {
      if (track.isYoutube && isDesktop) {
        // Linux: yt-dlp resolves the audio stream. One googlevideo
        // URL intermittently stalls in libmpv (setAudioSource never
        // completes / position stays 0) while a fresh resolve or
        // the other container plays immediately, and downloading
        // the same track works - so rotate fresh URLs/formats with
        // bounded waits and position proof, then, for short
        // tracks only, fall back to download-then-play from cache.
        _musicLoading = true;
        _emit();
        final watchUrl = 'https://www.youtube.com/watch?v=${track.path}';
        YtDlpInfo? info;
        var playing = false;
        for (final format in ytDlpStreamFormats) {
          if (stale() || playing) break;
          try {
            info = await _ytDlp.resolve(watchUrl, format: format);
            if (stale()) return;
            track = MusicTrack(
              path: track.path,
              name: info.title,
              artist: info.channel,
              album: 'YouTube',
              durationMs: info.duration?.inMilliseconds ?? track.durationMs,
              source: 'youtube',
              artworkUrl: info.thumbnailUrl,
            );
            _queue[index] = track;
            _currentTrack = track;
            await _musicPlayer
                .pause()
                .timeout(const Duration(seconds: 5), onTimeout: () {});
            await _musicPlayer
                .setAudioSource(AudioSource.uri(info.streamUrl,
                    headers: info.httpHeaders.isEmpty
                        ? youtubePlaybackHeaders
                        : info.httpHeaders))
                .timeout(const Duration(seconds: 10));
            if (stale()) return;
            unawaited(_musicPlayer.play());
            final sw = Stopwatch()..start();
            while (sw.elapsed < const Duration(seconds: 8) &&
                _musicPlayer.position.inMilliseconds < 300 &&
                !stale()) {
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
            if (stale()) return;
            playing = _musicPlayer.position.inMilliseconds >= 300;
          } on YtDlpException catch (e) {
            if (e.kind == YtDlpError.missing) rethrow;
          } catch (_) {
            // Stalled URL: stop and try the next fresh one.
          }
          if (!playing) await _resetMusicPlayer();
        }
        if (!playing && !stale()) {
          // Download-then-play fallback, short tracks only (a 4h
          // mix would be hundreds of MB; its stream retries above
          // are the right path there).
          final seconds = info?.duration?.inSeconds ?? track.durationMs ~/ 1000;
          if (seconds > 0 && seconds <= 20 * 60) {
            final cacheDir = Directory(YtDlpService.cacheDirectory());
            await cacheDir.create(recursive: true);
            String? cached;
            await for (final e in cacheDir.list()) {
              if (e is File && e.path.contains('[${track.path}]')) {
                cached = e.path;
                break;
              }
            }
            cached ??= await _ytDlp.download(
              watchUrl,
              cacheDir.path,
              mp3: false,
              handle: YtDlpDownload(),
            );
            if (stale()) return;
            await _musicPlayer.setFilePath(cached);
            unawaited(_musicPlayer.play());
            final sw = Stopwatch()..start();
            while (sw.elapsed < const Duration(seconds: 8) &&
                _musicPlayer.position.inMilliseconds < 300 &&
                !stale()) {
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
            if (stale()) return;
            playing = _musicPlayer.position.inMilliseconds >= 300;
          }
        }
        if (stale()) return;
        if (!playing) {
          throw const YtDlpException(YtDlpError.failed);
        }
        _musicLoading = false;
      } else if (track.isYoutube) {
        // Android: stream first (every candidate, fresh ExoPlayer
        // between attempts), then — short tracks only — download
        // itag 140 M4A to app storage (.part, then rename) and
        // play the local file. Extraction succeeding while the
        // position never advances (Sia « Snowman » UWCwaMY6Uo4)
        // used to end in a generic error here; desktop already
        // had this fallback via yt-dlp, Android had none. The
        // downloaded copy stays in the local list (YouTube badge,
        // delete removes it) and later taps play it offline
        // without touching googlevideo at all.
        _musicLoading = true;
        _emit();
        var loaded = false;
        var downloadedNow = false;
        YoutubeFailureKind? lastFailure;
        // True while the current player has not loaded anything
        // since it was created: avoids creating two fresh players
        // back to back between attempts.
        var playerIsFresh = false;

        Future<void> freshPlayer() async {
          if (playerIsFresh) return;
          await _resetMusicPlayer();
          playerIsFresh = true;
        }

        /// Plays a local file (offline copy / fresh download) on a
        /// fresh player, with position proof. On failure the
        /// player is reset again so the next attempt is clean.
        Future<bool> playLocalFile(File file, String phase) async {
          await freshPlayer();
          if (stale()) return false;
          Object? playError;
          try {
            await _musicPlayer
                .setFilePath(file.path)
                .timeout(const Duration(seconds: 15));
            if (stale()) return false;
            playerIsFresh = false;
            unawaited(_musicPlayer
                .play()
                .then((_) {}, onError: (Object e) => playError = e));
            if (await _waitForMusicProgress(stale)) {
              _ytLog('YT_LOCAL_PLAY_OK', track.path, detail: 'phase=$phase');
              return true;
            }
            if (stale()) return false;
            throw playError ?? TimeoutException('youtube no progress');
          } catch (e) {
            if (stale()) return false;
            lastFailure = classifyYoutubeFailure(e);
            _ytLog(lastFailure!.logCode, track.path, detail: 'phase=$phase');
            await _resetMusicPlayer();
            playerIsFresh = true;
            return false;
          }
        }

        // 0) Offline copy from an earlier fallback: play it
        //    directly, no extraction, no googlevideo, no data.
        final offline = await _existingYoutubeOffline(track.path);
        if (stale()) return;
        if (offline != null) {
          _ytLog('YT_OFFLINE_HIT', track.path);
          loaded = await playLocalFile(offline, 'offline');
          if (stale()) return;
          if (!loaded) {
            _ytLog('YT_OFFLINE_PLAY_FAILED', track.path, detail: 'next=stream');
          }
        }

        for (var attempt = 0; attempt < 2 && !loaded && !stale(); attempt++) {
          YoutubeResolvedAudio resolved;
          try {
            resolved = await _youtube.resolve(track.path,
                forceRefresh: attempt > 0, attempt: attempt);
          } on YoutubeAudioException catch (e) {
            // Permanent failures (live/private/bad link) will not
            // heal by rotating clients; transient ones might.
            _ytLog(youtubeAudioErrorLogCode(e.kind), track.path,
                detail: 'attempt=$attempt phase=resolve');
            if (e.kind == YoutubeAudioError.live ||
                e.kind == YoutubeAudioError.unavailable ||
                e.kind == YoutubeAudioError.invalidLink ||
                attempt == 1) {
              rethrow;
            }
            lastFailure = classifyYoutubeFailure(e);
            continue;
          }
          if (stale()) return;
          // Refresh display metadata from YouTube (real title);
          // keep the list title when the resolver has none.
          track = MusicTrack(
            path: track.path,
            name: resolved.title.isNotEmpty ? resolved.title : track.name,
            artist:
                resolved.channel.isNotEmpty ? resolved.channel : track.artist,
            album: 'YouTube',
            durationMs: resolved.duration?.inMilliseconds ?? track.durationMs,
            source: 'youtube',
            artworkUrl: resolved.thumbnailUrl,
          );
          _queue[index] = track;
          _currentTrack = track;
          _emit();
          _ytLog('YT_RESOLVED', track.path,
              detail: 'attempt=$attempt '
                  'itags=${resolved.streamCandidates.map((c) => c.effectiveItag ?? -1).join(',')} '
                  'durationSec=${resolved.duration?.inSeconds ?? -1}');

          // 1) Stream candidates, fresh player between attempts.
          for (final candidate in resolved.streamCandidates.take(3)) {
            if (stale() || loaded) break;
            await freshPlayer();
            if (stale()) return;
            Object? playError;
            try {
              // Headers go natively to ExoPlayer (no proxy, see
              // music_audio_handler.dart).
              await _musicPlayer
                  .setAudioSource(AudioSource.uri(candidate.url,
                      headers: youtubePlaybackHeaders))
                  .timeout(const Duration(seconds: 15));
              if (stale()) return;
              playerIsFresh = false;
              unawaited(_musicPlayer
                  .play()
                  .then((_) {}, onError: (Object e) => playError = e));
              if (await _waitForMusicProgress(stale,
                  bound: const Duration(seconds: 10))) {
                loaded = true;
                _ytLog('YT_STREAM_OK', track.path,
                    detail:
                        'attempt=$attempt itag=${candidate.effectiveItag ?? -1}');
                break;
              }
              if (stale()) return;
              throw playError ?? TimeoutException('youtube no progress');
            } catch (e) {
              if (stale()) return;
              lastFailure = classifyYoutubeFailure(e);
              // Rejected (googlevideo said no) vs stalled (loaded,
              // position never moved) stay distinct in the log
              // and, if everything fails, in the friendly message.
              _ytLog(lastFailure!.logCode, track.path,
                  detail: 'attempt=$attempt '
                      'itag=${candidate.effectiveItag ?? -1} phase=stream');
              await _resetMusicPlayer();
              playerIsFresh = true;
            }
          }
          if (loaded || stale()) break;
          _youtube.invalidate(track.path);

          // 2) Download-then-play fallback, short tracks only.
          final duration = resolved.duration ??
              (track.durationMs > 0 ? track.duration : null);
          if (!youtubeDownloadFallbackEligible(duration)) {
            _ytLog('YT_DOWNLOAD_SKIPPED', track.path,
                detail:
                    'attempt=$attempt reason=duration durationSec=${duration?.inSeconds ?? -1}');
            continue;
          }
          final m4a = resolved.m4aCandidate;
          if (m4a == null) {
            // Only WebM/Opus on offer: never save that as .m4a.
            // The next attempt re-resolves via another client,
            // which usually offers itag 140.
            _ytLog('YT_DOWNLOAD_NO_M4A', track.path,
                detail: 'attempt=$attempt');
            continue;
          }
          try {
            _youtubeDownloading = true;
            _youtubeDownloadProgress = null;
            _emit();
            _ytLog('YT_DOWNLOAD_START', track.path,
                detail: 'attempt=$attempt itag=${m4a.effectiveItag ?? -1}');
            final file = await _downloadYoutubeOffline(track, resolved, m4a,
                stale: stale);
            // Keep/register the offline copy even if the student
            // tapped another track meanwhile: the file is theirs.
            await _registerYoutubeOffline(
              file,
              YoutubeOfflineMetadata(
                videoId: track.path,
                title: track.name,
                channel: track.artist,
                durationMs: duration!.inMilliseconds,
                artworkUrl: resolved.thumbnailUrl,
                downloadedAtSeconds:
                    DateTime.now().millisecondsSinceEpoch ~/ 1000,
              ),
            );
            downloadedNow = true;
            _ytLog('YT_DOWNLOAD_OK', track.path,
                detail: 'bytes=${await file.length()}');
            if (stale()) return;
            loaded = await playLocalFile(file, 'download');
            if (stale()) return;
            if (!loaded) {
              _ytLog('YT_DOWNLOAD_PLAY_FAILED', track.path,
                  detail: 'attempt=$attempt');
            }
          } on YoutubeAudioException catch (e) {
            if (stale()) return;
            lastFailure = classifyYoutubeFailure(e);
            _ytLog(
                switch (e.kind) {
                  YoutubeAudioError.streamRejected => 'YT_DOWNLOAD_REJECTED',
                  YoutubeAudioError.streamStalled => 'YT_DOWNLOAD_STALLED',
                  _ => youtubeAudioErrorLogCode(e.kind),
                },
                track.path,
                detail: 'attempt=$attempt phase=download');
          } catch (e) {
            if (stale()) return;
            lastFailure = classifyYoutubeFailure(e);
            _ytLog('YT_DOWNLOAD_FAILED', track.path,
                detail: 'attempt=$attempt');
          } finally {
            if (!stale()) {
              _youtubeDownloading = false;
              _youtubeDownloadProgress = null;
              _emit();
            }
          }
        }
        if (stale()) return;
        if (!loaded) {
          // Leave a clean player behind: the next tap (local song
          // included) must not inherit this stall.
          await _resetMusicPlayer();
          throw YoutubeAudioException(
              lastFailure?.audioError ?? YoutubeAudioError.extractionFailed);
        }
        if (downloadedNow && !auto) {
          _message = _isAr
              ? 'تنزّل الصوت: يخدم توا ويقعد في موسيقى التليفون، يخدم حتى بلا connexion.'
              : "L'audio a été téléchargé : il joue maintenant et reste dans ta musique locale, même sans connexion.";
        }
        _musicLoading = false;
      } else if (!isDesktop) {
        if (track.isPhone) {
          await _musicPlayer
              .setAudioSource(AudioSource.uri(Uri.parse(track.path)));
        } else {
          await _musicPlayer.setFilePath(track.path);
        }
      } else {
        // Local file on desktop: same poisoned-player guard as
        // YouTube - pause first, bounded load, position proof,
        // and one retry on a fresh player.
        var playing = false;
        for (var attempt = 0; attempt < 2 && !playing && !stale(); attempt++) {
          try {
            await _musicPlayer
                .pause()
                .timeout(const Duration(seconds: 5), onTimeout: () {});
            await _musicPlayer
                .setFilePath(track.path)
                .timeout(const Duration(seconds: 15));
            if (stale()) return;
            unawaited(_musicPlayer.play());
            final sw = Stopwatch()..start();
            while (sw.elapsed < const Duration(seconds: 8) &&
                _musicPlayer.position.inMilliseconds < 300 &&
                !stale()) {
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
            if (stale()) return;
            playing = _musicPlayer.position.inMilliseconds >= 300;
          } catch (_) {
            playing = false;
          }
          if (!playing && attempt == 0) await _resetMusicPlayer();
        }
        if (stale()) return;
        if (!playing) throw StateError('local playback failed');
      }
      _musicPreparing = false;
      await _musicPlayer.setVolume(_musicVolume);
      _audioHandler?.showTrack(
        track,
        duration: _musicPlayer.duration ?? track.duration,
        shuffle: _shuffle,
        repeatMode: _repeatMode,
      );
      unawaited(_attachNotificationArtwork(track));
      // play()'s future completes only on pause/end; awaiting it
      // would hang this call for the whole track.
      unawaited(_musicPlayer.play());
    } on YtDlpException catch (e) {
      _musicLoading = false;
      _musicPreparing = false;
      _musicLoadFailed = true;
      _audioHandler?.clearTrack();
      if (e.kind == YtDlpError.missing) _ytDlpAvailable = false;
      _message = e.kind == YtDlpError.missing
          ? (_isAr
              ? 'yt-dlp موش مركّب. ركّبو بـ: ${YtDlpService.installCommand}'
              : "yt-dlp n'est pas installé. Installe-le : ${YtDlpService.installCommand}")
          : youtubeAudioErrorMessage(YoutubeAudioError.extractionFailed,
              isAr: _isAr);
    } on YoutubeAudioException catch (e) {
      _musicLoading = false;
      _musicPreparing = false;
      // Auto-advance past an unplayable video instead of stalling
      // the whole queue; a manual tap keeps the error + retry.
      if (auto && skips < _queue.length) {
        final next = nextQueueIndex(
          length: _queue.length,
          current: index,
          auto: true,
          repeatMode: _repeatMode == MusicRepeatMode.one
              ? MusicRepeatMode.off
              : _repeatMode,
          shuffle: _shuffle,
          randomBelow: _random.nextInt,
        );
        if (next != null && next != index) {
          await _playQueueAt(next, auto: true, skips: skips + 1);
          return;
        }
      }
      _musicLoadFailed = true;
      _audioHandler?.clearTrack();
      _message = youtubeAudioErrorMessage(e.kind, isAr: _isAr);
    } catch (_) {
      _musicLoading = false;
      _musicPreparing = false;
      _musicLoadFailed = true;
      _audioHandler?.clearTrack();
      _message = track.isYoutube
          ? youtubeAudioErrorMessage(YoutubeAudioError.extractionFailed,
              isAr: _isAr)
          : (_isAr
              ? 'ما نجمناش نشغّلو « ${track.name} »، جرّب ملف آخر.'
              : 'Impossible de lire « ${track.name} », essaie un autre fichier.');
    } finally {
      // A stale YouTube attempt must never leave its loading state
      // on the track that replaced it (phone, 2026-12-23); only
      // the current generation owns the flags.
      if (!stale()) {
        _musicLoading = false;
        _musicPreparing = false;
        _youtubeDownloading = false;
        _youtubeDownloadProgress = null;
      }
    }
    _emit();
  }

  /// Retries loading the current track (bottom-player error state).
  Future<void> retryMusic() async {
    final index = _queueIndex;
    if (index == null) return;
    final track = _currentTrack;
    if (track != null && track.isYoutube) _youtube.invalidate(track.path);
    await _playQueueAt(index);
  }

  Future<void> _playCurrentOrFirst() async {
    if (_musicPlayer.playing) return;
    if (_currentTrack != null && _musicPlayer.duration != null) {
      await _musicPlayer.play();
      _emit();
    } else if (_queue.isNotEmpty) {
      await _playQueueAt(_queueIndex ?? 0);
    } else if (_playlist.isNotEmpty) {
      await playTrack(0);
    }
  }

  Future<void> toggleMusic() async {
    if (_musicPlayer.playing) {
      await _musicPlayer.pause();
      _emit();
    } else {
      await _playCurrentOrFirst();
    }
  }

  Future<void> nextTrack({bool auto = false}) async {
    if (_queue.isEmpty) {
      if (_playlist.isEmpty) return;
      _queue = List.of(_playlist);
    }
    if (auto &&
        _repeatMode == MusicRepeatMode.one &&
        _musicPlayer.duration != null) {
      await _musicPlayer.seek(Duration.zero);
      await _musicPlayer.play();
      _emit();
      return;
    }
    final next = nextQueueIndex(
      length: _queue.length,
      current: _queueIndex,
      auto: auto,
      repeatMode: _repeatMode,
      shuffle: _shuffle,
      randomBelow: _random.nextInt,
    );
    if (next == null) {
      await _musicPlayer.stop();
      _currentTrackIndex = null;
      _queue = [];
      _queueIndex = null;
      _currentTrack = null;
      _audioHandler?.clearTrack();
      _emit();
      return;
    }
    await _playQueueAt(next, auto: auto);
  }

  Future<void> previousTrack() async {
    if (_queue.isEmpty) {
      if (_playlist.isEmpty) return;
      _queue = List.of(_playlist);
    }
    // Like most players: restart the track if it already played a bit.
    if (_musicPlayer.position > const Duration(seconds: 3)) {
      await _musicPlayer.seek(Duration.zero);
      _emit();
      return;
    }
    final prev = previousQueueIndex(
      length: _queue.length,
      current: _queueIndex,
      shuffle: _shuffle,
      randomBelow: _random.nextInt,
    );
    if (prev != null) await _playQueueAt(prev);
  }

  Future<void> seekMusic(Duration position) async {
    await _musicPlayer.seek(position);
    _emit();
  }

  /// Removes a picked file. Phone-library songs are never deleted
  /// from the phone here — they simply stay in the list.
  Future<void> removeTrack(int index) async {
    if (index < 0 || index >= _playlist.length) return;
    final track = _playlist[index];
    if (track.isPhone) return;
    // Also current when this offline file is playing through its
    // YouTube queue entry (path = video id there, file name here).
    final wasCurrent = _currentTrackIndex == index ||
        (_currentTrack?.isYoutube == true &&
            track.source == 'youtube-download' &&
            track.path.endsWith('/${_currentTrack!.path}.m4a'));
    _pickedTracks.removeWhere((t) => t.key == track.key);
    _downloadedTracks.removeWhere((t) => t.key == track.key);
    _manualOrder.remove(track.key);
    if (wasCurrent) {
      // Invalidate any in-flight load of the deleted file.
      _playGeneration++;
      await _musicPlayer.stop();
      _currentTrackIndex = null;
      _queue = [];
      _queueIndex = null;
      _currentTrack = null;
      _musicLoading = false;
      _musicPreparing = false;
      _musicLoadFailed = false;
      _youtubeDownloading = false;
      _youtubeDownloadProgress = null;
      _audioHandler?.clearTrack();
    }
    _rebuildPlaylist();
    try {
      final file = File(track.path);
      if (await file.exists()) await file.delete();
      if (track.source == 'youtube-download') {
        // Sidecar + any leftover .part go with the offline copy.
        // The YouTube list entry is untouched: deleting the
        // offline row never deletes the student's list, and
        // deleting a list entry never deletes this file.
        final base = track.path.endsWith('.m4a')
            ? track.path.substring(0, track.path.length - 4)
            : track.path;
        for (final extra in [File('$base.json'), File('${track.path}.part')]) {
          if (await extra.exists()) await extra.delete();
        }
      }
    } catch (_) {}
    await _persist();
    _emit();
  }

  Future<void> setMusicVolume(double volume) async {
    _musicVolume = volume.clamp(0.0, 1.0);
    await _musicPlayer.setVolume(_musicVolume);
    await _persist();
    _emit();
  }

  void setMusicWithTimer(bool enabled) {
    _musicWithTimer = enabled;
    _persist();
    _emit();
  }

  // ------------------------------------------------------------------
  // Ambiance (generated loops bundled with the app)
  // ------------------------------------------------------------------

  static const ambientAssets = {
    'rain': 'assets/audio/rain.ogg',
    'library': 'assets/audio/library.ogg',
    'sea': 'assets/audio/sea.ogg',
  };

  /// Desktop media_kit cannot open Flutter asset paths via
  /// just_audio setAsset (grey/no-play); extract to cache file.
  Future<void> _setBundledAsset(AudioPlayer player, String asset) async {
    if (!isDesktop) {
      await player.setAsset(asset);
      return;
    }
    final data = await rootBundle.load(asset);
    final dir = await getApplicationCacheDirectory();
    final file = File("${dir.path}/${asset.split("/").last}");
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
    await player.setFilePath(file.path);
  }

  Future<void> toggleAmbient(String kind) async {
    try {
      if (_ambientKind == kind && _ambientPlayer.playing) {
        await _ambientPlayer.pause();
      } else if (_ambientKind == kind) {
        await _ambientPlayer.play();
      } else {
        _ambientKind = kind;
        await _setBundledAsset(_ambientPlayer, ambientAssets[kind]!);
        await _ambientPlayer.setLoopMode(LoopMode.one);
        await _ambientPlayer.setVolume(_ambientVolume);
        await _ambientPlayer.play();
      }
    } catch (_) {
      _message = _isAr
          ? 'ما نجمناش نشغّلو الصوت هذا، عاود جرّب.'
          : 'Impossible de jouer ce son, réessaie.';
    }
    _emit();
  }

  Future<void> setAmbientVolume(double volume) async {
    _ambientVolume = volume.clamp(0.0, 1.0);
    await _ambientPlayer.setVolume(_ambientVolume);
    await _persist();
    _emit();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    for (final sub in _subs) {
      sub.cancel();
    }
    _audioHandler?.unbind();
    if (_audioHandler == null) {
      // Fallback player created by this notifier. The handler-owned
      // player must survive for background playback.
      _musicPlayer.dispose();
    }
    _ambientPlayer.dispose();
    _chimePlayer.dispose();
    _youtube.dispose();
    super.dispose();
  }
}

final pomodoroProvider = StateNotifierProvider<PomodoroNotifier, PomodoroState>(
  (ref) => PomodoroNotifier(ref),
);
