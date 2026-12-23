import 'dart:async';
import 'dart:ui' show Color;

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/platform.dart';
import 'music_logic.dart';

/// The single Android media-session handler for Mon Campus music
/// (phone library + YouTube audio streams). Created once in main(); null only if the platform refused
/// to initialise it, in which case music still plays in-app.
MusicAudioHandler? musicAudioHandler;

Future<MusicAudioHandler?> initMusicAudioHandler() async {
  // No Android media session on Linux: in-app controls only
  // (MPRIS/KDE controls are a possible v2).
  if (isDesktop) return null;
  if (musicAudioHandler != null) return musicAudioHandler;
  try {
    musicAudioHandler = await AudioService.init<MusicAudioHandler>(
      builder: MusicAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'tn.fstsbz.moncampus.channel.audio',
        androidNotificationChannelName: 'Musique Mon Campus',
        androidNotificationChannelDescription:
            'Lecture de la musique de Mon Campus',
        notificationColor: Color(0xFF1974A0),
        androidNotificationIcon: 'drawable/ic_stat_music',
        // Keep the foreground service while paused: on Android 12+
        // resuming from the notification / headset after the service
        // dropped to background can be refused by the system. The
        // stop button in the notification ends it cleanly instead.
        androidStopForegroundOnPause: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
  } catch (_) {
    // Music must never block app startup: fall back to in-app only.
    musicAudioHandler = null;
  }
  return musicAudioHandler;
}

/// Media-session item for one local song. Pure, so it is unit-tested.
MediaItem mediaItemForTrack(
  MusicTrack track, {
  Duration? duration,
  Uri? artUri,
}) {
  final effectiveDuration = (duration != null && duration > Duration.zero)
      ? duration
      : (track.durationMs > 0 ? track.duration : null);
  return MediaItem(
    id: track.key,
    title: track.name.trim().isEmpty ? 'Sans titre' : track.name,
    artist: track.artist.trim().isEmpty ? 'Mon Campus' : track.artist,
    album: track.album.trim().isEmpty ? null : track.album,
    duration: effectiveDuration,
    // YouTube tracks carry their thumbnail URL: the notification /
    // lock screen shows it without any local file.
    artUri: artUri ??
        (track.artworkUrl.isNotEmpty ? Uri.tryParse(track.artworkUrl) : null),
  );
}

AudioServiceRepeatMode audioServiceRepeatMode(MusicRepeatMode mode) =>
    switch (mode) {
      MusicRepeatMode.off => AudioServiceRepeatMode.none,
      MusicRepeatMode.one => AudioServiceRepeatMode.one,
      MusicRepeatMode.all => AudioServiceRepeatMode.all,
    };

MusicRepeatMode musicRepeatMode(AudioServiceRepeatMode mode) => switch (mode) {
      AudioServiceRepeatMode.none => MusicRepeatMode.off,
      AudioServiceRepeatMode.one => MusicRepeatMode.one,
      AudioServiceRepeatMode.all => MusicRepeatMode.all,
      AudioServiceRepeatMode.group => MusicRepeatMode.all,
    };

/// Buttons shown in the media notification, in order. The compact
/// view keeps previous / play-pause / next (indices 0, 1, 3).
List<MediaControl> musicMediaControls({required bool playing}) => [
      MediaControl.skipToPrevious,
      if (playing) MediaControl.pause else MediaControl.play,
      MediaControl.stop,
      MediaControl.skipToNext,
    ];

typedef MusicControlCallback = Future<void> Function();
typedef MusicShuffleCallback = Future<void> Function(bool enabled);
typedef MusicRepeatCallback = Future<void> Function(MusicRepeatMode mode);
typedef MusicPlayFromIdCallback = Future<void> Function(String trackKey);

/// Bridges the Pomodoro local-music player to Android's media
/// session: notification + lock-screen controls, headset/Bluetooth
/// buttons and background playback through a foreground service.
///
/// The playlist logic (order, shuffle, repeat, Pomodoro link) stays
/// in PomodoroNotifier; this handler only forwards system requests
/// to it through the bound callbacks and broadcasts player state.
class MusicAudioHandler extends BaseAudioHandler with SeekHandler {
  // Headers must go natively to ExoPlayer: just_audio's local proxy
  // (default when headers are set) stalls on googlevideo streams,
  // which regressed YouTube to stuck 'Preparation' on mobile in
  // v1.3.11+ when playback headers were added.
  // Not final: a stalled googlevideo load poisons ExoPlayer the
  // same way it poisons libmpv on desktop — every later load can
  // inherit the stall — so [resetPlayer] swaps in a fresh player
  // between attempts while this handler (and its media session /
  // notification) stays the same.
  AudioPlayer player = AudioPlayer(useProxyForRequestHeaders: false);

  MusicControlCallback? _onPlay;
  MusicControlCallback? _onPause;
  MusicControlCallback? _onStop;
  MusicControlCallback? _onSkipToNext;
  MusicControlCallback? _onSkipToPrevious;
  MusicShuffleCallback? _onShuffleChanged;
  MusicRepeatCallback? _onRepeatChanged;
  MusicPlayFromIdCallback? _onPlayFromId;

  bool _shuffle = false;
  MusicRepeatMode _repeatMode = MusicRepeatMode.off;
  StreamSubscription<PlaybackEvent>? _eventSub;

  MusicAudioHandler() {
    _subscribeToPlayer();
  }

  void _subscribeToPlayer() {
    _eventSub = player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (_) => _broadcast(),
    );
  }

  /// Throws the current ExoPlayer away and starts clean, keeping
  /// the media session, notification and bound callbacks. Called
  /// between YouTube attempts (and before download-then-play) so
  /// a stalled/rejected googlevideo load cannot poison the next
  /// candidate or the local file after it. The old player is
  /// stopped with a bound — a hung stop must not hang the retry —
  /// then disposed without awaiting it.
  Future<void> resetPlayer({double? volume}) async {
    final old = player;
    await _eventSub?.cancel();
    player = AudioPlayer(useProxyForRequestHeaders: false);
    _subscribeToPlayer();
    if (volume != null) {
      try {
        await player.setVolume(volume);
      } catch (_) {}
    }
    _broadcast();
    unawaited(() async {
      try {
        await old.stop().timeout(const Duration(seconds: 2));
      } catch (_) {}
      try {
        await old.dispose();
      } catch (_) {}
    }());
  }

  void bind({
    required MusicControlCallback onPlay,
    required MusicControlCallback onPause,
    required MusicControlCallback onStop,
    required MusicControlCallback onSkipToNext,
    required MusicControlCallback onSkipToPrevious,
    required MusicShuffleCallback onShuffleChanged,
    required MusicRepeatCallback onRepeatChanged,
    required MusicPlayFromIdCallback onPlayFromId,
  }) {
    _onPlay = onPlay;
    _onPause = onPause;
    _onStop = onStop;
    _onSkipToNext = onSkipToNext;
    _onSkipToPrevious = onSkipToPrevious;
    _onShuffleChanged = onShuffleChanged;
    _onRepeatChanged = onRepeatChanged;
    _onPlayFromId = onPlayFromId;
  }

  void unbind() {
    _onPlay = null;
    _onPause = null;
    _onStop = null;
    _onSkipToNext = null;
    _onSkipToPrevious = null;
    _onShuffleChanged = null;
    _onRepeatChanged = null;
    _onPlayFromId = null;
  }

  /// Shows [track] in the media notification. Artwork is attached
  /// afterwards with [updateArtwork] so playback never waits on it.
  void showTrack(
    MusicTrack track, {
    Duration? duration,
    required bool shuffle,
    required MusicRepeatMode repeatMode,
  }) {
    _shuffle = shuffle;
    _repeatMode = repeatMode;
    mediaItem.add(mediaItemForTrack(track, duration: duration));
    _broadcast();
  }

  void updateArtwork(String trackKey, Uri artUri) {
    final current = mediaItem.valueOrNull;
    if (current == null || current.id != trackKey) return;
    mediaItem.add(current.copyWith(artUri: artUri));
  }

  void updateModes({
    required bool shuffle,
    required MusicRepeatMode repeatMode,
  }) {
    _shuffle = shuffle;
    _repeatMode = repeatMode;
    _broadcast();
  }

  void clearTrack() {
    mediaItem.add(null);
    queue.add(const []);
    _broadcast();
  }

  void _broadcast() {
    final item = mediaItem.valueOrNull;
    if (item == null) {
      playbackState.add(PlaybackState(
        processingState: AudioProcessingState.idle,
        playing: false,
        controls: const [],
        systemActions: const {},
        repeatMode: audioServiceRepeatMode(_repeatMode),
        shuffleMode: _shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ));
      return;
    }
    playbackState.add(PlaybackState(
      controls: musicMediaControls(playing: player.playing),
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
      },
      androidCompactActionIndices: const [0, 1, 3],
      processingState: switch (player.processingState) {
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: player.playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
      repeatMode: audioServiceRepeatMode(_repeatMode),
      shuffleMode:
          _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    ));
  }

  @override
  Future<void> play() async {
    final callback = _onPlay;
    if (callback != null) {
      await callback();
    } else {
      await player.play();
    }
    _broadcast();
  }

  @override
  Future<void> pause() async {
    final callback = _onPause;
    if (callback != null) {
      await callback();
    } else {
      await player.pause();
    }
    _broadcast();
  }

  @override
  Future<void> stop() async {
    final callback = _onStop;
    if (callback != null) {
      await callback();
    } else {
      await player.stop();
    }
    mediaItem.add(null);
    queue.add(const []);
    await super.stop();
    _broadcast();
  }

  @override
  Future<void> seek(Duration position) async {
    await player.seek(position);
    _broadcast();
  }

  @override
  Future<void> skipToNext() async {
    await _onSkipToNext?.call();
    _broadcast();
  }

  @override
  Future<void> skipToPrevious() async {
    await _onSkipToPrevious?.call();
    _broadcast();
  }

  @override
  Future<void> playFromMediaId(String mediaId,
      [Map<String, dynamic>? extras]) async {
    await _onPlayFromId?.call(mediaId);
    _broadcast();
  }

  @override
  Future<void> playMediaItem(MediaItem mediaItem) =>
      playFromMediaId(mediaItem.id);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _shuffle = shuffleMode != AudioServiceShuffleMode.none;
    await _onShuffleChanged?.call(_shuffle);
    _broadcast();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeatMode = musicRepeatMode(repeatMode);
    await _onRepeatChanged?.call(_repeatMode);
    _broadcast();
  }

  /// Swiping the app away while music plays must not kill the music
  /// (the foreground service keeps it). Paused + swiped away = stop.
  @override
  Future<void> onTaskRemoved() async {
    if (!player.playing) await stop();
  }

  @override
  Future<void> onNotificationDeleted() => stop();

  Future<void> disposeHandler() async {
    await _eventSub?.cancel();
    await player.dispose();
  }
}
