import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import 'pomodoro_provider.dart';

/// Hybrid music player (approved preview
/// mon-campus-bubble-player-preview):
///
/// * Inside Focus (/pomodoro, its Musique/stats pages included) the
///   full player bar stays pinned at the bottom on wide desktop
///   windows; on phone the Focus player card is the bar.
/// * Everywhere else a Messenger-like bubble (62px) floats over the
///   app whenever a track is loaded (playing or paused): draggable,
///   snaps to the nearest edge with a light spring (320ms,
///   transform/opacity only, no blur), tap expands a mini-player
///   (seek, shuffle, repeat, volume, queue, fullscreen, close),
///   drag onto the ✕ target — or the mini-player close button —
///   hides it until the next track or the next play.
/// * Fullscreen is the existing gradient player (no blur, no grey
///   blocks). The audio engine and YouTube extraction are untouched:
///   this file only changes where the controls live.
/// * Keyboard (desktop): Espace play/pause, ←/→ seek ∓10s,
///   ↑/↓ volume, Échap closes fullscreen / mini-player. Shortcuts
///   never fire while typing in a text field.
///
/// Integration: app.dart wraps the whole app in
/// `DesktopPlayerShell(currentPath: path, hideOnPomodoro: true, …)`
/// (bubble elsewhere; Focus is handled by the shell embedded in the
/// Pomodoro screen, which shows the bar on wide desktop).
const double desktopPlayerBreakpoint = 1100;
const double musicBubbleSize = 62;
const Duration musicBubbleAnim = Duration(milliseconds: 320);

bool isDesktopPlayerWidth(BuildContext context) =>
    isDesktop && MediaQuery.sizeOf(context).width >= desktopPlayerBreakpoint;

String _fmt(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:'
      '${(s % 60).toString().padLeft(2, '0')}';
}

class DesktopPlayerShell extends ConsumerStatefulWidget {
  const DesktopPlayerShell({
    super.key,
    required this.child,
    this.currentPath,
    this.hideOnPomodoro = false,
    this.hidePlayer = false,
  });

  final Widget child;

  /// Current route path when integrated globally; null (or
  /// '/pomodoro') when embedded inside the Pomodoro screen itself.
  final String? currentPath;

  /// True for the global shell: inside Focus the embedded shell /
  /// phone player card own the controls, so the global one shows
  /// neither bar nor bubble there.
  final bool hideOnPomodoro;

  /// True when the signed-in role has no Focus/music space
  /// (club_admin): neither bar nor bubble ever shows.
  final bool hidePlayer;

  @override
  ConsumerState<DesktopPlayerShell> createState() => _DesktopPlayerShellState();
}

class _DesktopPlayerShellState extends ConsumerState<DesktopPlayerShell> {
  bool _expanded = false; // fullscreen
  bool _miniOpen = false;
  bool _dragging = false;
  Offset? _bubblePos; // top-left; null = default bottom-end corner
  String? _dismissedKey; // track key the bubble was hidden for
  bool _wasPlaying = false;

  bool get _isFocus {
    final path = widget.currentPath;
    return path == null || path == '/pomodoro' || path.startsWith('/pomodoro/');
  }

  bool get _suppressed {
    final path = widget.currentPath;
    if (path == '/login' || path == '/register') return true;
    if (widget.hideOnPomodoro && _isFocus && path != null) return true;
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || _suppressed) return false;
    if (!isDesktopPlayerWidth(context)) return false;
    final state = ref.read(pomodoroProvider);
    if (state.currentTrack == null) return false;
    // Never steal keys from a text field (search boxes, dialogs…).
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext != null &&
        (focusContext.widget is EditableText ||
            focusContext.findAncestorWidgetOfExactType<EditableText>() !=
                null)) {
      return false;
    }
    final notifier = ref.read(pomodoroProvider.notifier);
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if ((_expanded || _miniOpen) && event is KeyDownEvent) {
        setState(() {
          _expanded = false;
          _miniOpen = false;
        });
        return true;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) notifier.toggleMusic();
      return true; // also swallow repeats so the page never scrolls
    }
    if (event is KeyUpEvent) return false;
    if (key == LogicalKeyboardKey.arrowRight) {
      final target = state.musicPosition + const Duration(seconds: 10);
      notifier.seekMusic(
          target > state.musicDuration ? state.musicDuration : target);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final target = state.musicPosition - const Duration(seconds: 10);
      notifier.seekMusic(target < Duration.zero ? Duration.zero : target);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      notifier.setMusicVolume((state.musicVolume + 0.05).clamp(0.0, 1.0));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      notifier.setMusicVolume((state.musicVolume - 0.05).clamp(0.0, 1.0));
      return true;
    }
    return false;
  }

  void _hideBubble(String? trackKey) {
    setState(() {
      _dismissedKey = trackKey;
      _miniOpen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pomodoroProvider);
    final wide = isDesktopPlayerWidth(context);
    final track = state.currentTrack;
    final canShow = !_suppressed && track != null && !widget.hidePlayer;
    final dismissed = _dismissedKey != null && _dismissedKey == track?.key;
    final showBar = canShow && _isFocus && wide;
    final showBubble = canShow && !_isFocus && !dismissed && !_expanded;
    final showExpanded = canShow && _expanded;
    if ((track == null && _expanded) ||
        (_dismissedKey != null && track?.key != _dismissedKey) ||
        (_dismissedKey != null && !_wasPlaying && state.musicPlaying)) {
      // Track ended/stopped while fullscreen: do not pop back open
      // on the next track. A hidden bubble returns on the next
      // track, or when playback restarts after a pause.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          if (track == null) _expanded = false;
          if (track?.key != _dismissedKey ||
              (!_wasPlaying && state.musicPlaying)) {
            _dismissedKey = null;
          }
        });
      });
    }
    if (_wasPlaying != state.musicPlaying) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _wasPlaying = state.musicPlaying;
      });
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final phone = size.width < 820;
        // Default: bottom-end corner, above the phone bottom nav.
        final defaultPos = Offset(size.width - musicBubbleSize - 14,
            size.height - musicBubbleSize - (phone ? 104 : 28));
        var pos = _bubblePos ?? defaultPos;
        pos = Offset(
          pos.dx.clamp(8.0, math.max(8.0, size.width - musicBubbleSize - 8)),
          pos.dy.clamp(56.0, math.max(56.0, size.height - musicBubbleSize - 8)),
        );
        final dismissCenter = Offset(size.width / 2, size.height - 54);
        final bubbleCenter =
            pos + const Offset(musicBubbleSize / 2, musicBubbleSize / 2);
        final nearDismiss = (bubbleCenter - dismissCenter).distance < 76;
        final bubbleOnRight = bubbleCenter.dx > size.width / 2;
        final miniWidth = math.min(348.0, size.width - 24);
        return Stack(
          children: [
            Column(
              children: [
                Expanded(child: widget.child),
                AnimatedSwitcher(
                  duration: musicBubbleAnim,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => SizeTransition(
                    sizeFactor: animation,
                    alignment: const Alignment(0, -1),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: showBar
                      ? _DesktopPlayerBar(
                          key: const ValueKey('desktop-player-bar'),
                          onExpand: () => setState(() => _expanded = true),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('desktop-player-hidden')),
                ),
              ],
            ),
            // Drag-to-dismiss target, only while dragging the bubble.
            if (showBubble)
              Positioned(
                left: dismissCenter.dx - 28,
                top: dismissCenter.dy - 28,
                child: IgnorePointer(
                  child: AnimatedScale(
                    scale: _dragging ? (nearDismiss ? 1.25 : 1.0) : 0.4,
                    duration: musicBubbleAnim,
                    curve: Curves.easeOutBack,
                    child: AnimatedOpacity(
                      opacity: _dragging ? 1 : 0,
                      duration: musicBubbleAnim,
                      child: Container(
                        key: const ValueKey('music-bubble-dismiss'),
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: nearDismiss
                              ? AppColors.pink
                              : AppColors.ink.withValues(alpha: 0.88),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 1.5),
                        ),
                        child: const Icon(Icons.close,
                            color: Colors.white, size: 26),
                      ),
                    ),
                  ),
                ),
              ),
            // The floating bubble (everywhere except Focus).
            if (showBubble)
              AnimatedPositioned(
                duration: _dragging ? Duration.zero : musicBubbleAnim,
                curve: Curves.easeOutBack,
                left: pos.dx,
                top: pos.dy,
                child: _MusicBubble(
                  key: const ValueKey('music-bubble'),
                  state: state,
                  dragging: _dragging,
                  onTap: () => setState(() => _miniOpen = !_miniOpen),
                  onLongPress: () =>
                      ref.read(pomodoroProvider.notifier).toggleMusic(),
                  onDragStart: () => setState(() {
                    _dragging = true;
                    _bubblePos = pos;
                  }),
                  onDragUpdate: (delta) => setState(() {
                    final cur = _bubblePos ?? pos;
                    _bubblePos = Offset(
                      (cur.dx + delta.dx).clamp(
                          8.0, math.max(8.0, size.width - musicBubbleSize - 8)),
                      (cur.dy + delta.dy).clamp(56.0,
                          math.max(56.0, size.height - musicBubbleSize - 8)),
                    );
                  }),
                  onDragEnd: () {
                    final cur = _bubblePos ?? pos;
                    final center = cur +
                        const Offset(musicBubbleSize / 2, musicBubbleSize / 2);
                    if ((center - dismissCenter).distance < 76) {
                      setState(() => _dragging = false);
                      _hideBubble(track.key);
                      return;
                    }
                    // Snap to the nearest horizontal edge, springy.
                    setState(() {
                      _dragging = false;
                      _bubblePos = Offset(
                        center.dx > size.width / 2
                            ? size.width - musicBubbleSize - 14
                            : 14,
                        cur.dy,
                      );
                    });
                  },
                ),
              ),
            // Mini-player expanded from the bubble.
            if (showBubble && _miniOpen)
              Positioned(
                left: bubbleOnRight ? null : 12,
                right: bubbleOnRight ? 12 : null,
                bottom: phone ? 92 : 24,
                width: miniWidth,
                child: _BubbleMiniPlayer(
                  key: const ValueKey('music-bubble-mini'),
                  alignRight: bubbleOnRight,
                  onClose: () => _hideBubble(track.key),
                  onCollapse: () => setState(() => _miniOpen = false),
                  onFullscreen: () => setState(() {
                    _miniOpen = false;
                    _expanded = true;
                  }),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !showExpanded,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.06),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: showExpanded
                      ? _DesktopFullscreenPlayer(
                          key: const ValueKey('desktop-fullscreen-player'),
                          onCollapse: () => setState(() => _expanded = false),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('desktop-fullscreen-hidden')),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Messenger-like floating bubble: circular artwork, progress ring,
/// play/pause badge. Drag moves it (edge snap + ✕ dismiss handled by
/// the shell), tap expands the mini-player, long-press play/pause.
class _MusicBubble extends StatelessWidget {
  const _MusicBubble({
    super.key,
    required this.state,
    required this.dragging,
    required this.onTap,
    required this.onLongPress,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final PomodoroState state;
  final bool dragging;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    final track = state.currentTrack!;
    final duration = state.musicDuration.inMilliseconds;
    final progress = duration == 0
        ? 0.0
        : (state.musicPosition.inMilliseconds / duration).clamp(0.0, 1.0);
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      onPanStart: (_) => onDragStart(),
      onPanUpdate: (d) => onDragUpdate(d.delta),
      onPanEnd: (_) => onDragEnd(),
      child: AnimatedScale(
        scale: dragging ? 1.1 : 1.0,
        duration: musicBubbleAnim,
        curve: Curves.easeOutBack,
        child: Container(
          width: musicBubbleSize,
          height: musicBubbleSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.ink,
            border: Border.all(color: AppColors.lime, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: musicBubbleSize - 4,
                height: musicBubbleSize - 4,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 3,
                  color: AppColors.lime,
                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                ),
              ),
              DesktopTrackArtwork(track: track, size: 48, circle: true),
              PositionedDirectional(
                end: 1,
                bottom: 1,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.lime,
                  ),
                  child: state.musicLoading
                      ? const Padding(
                          padding: EdgeInsets.all(4),
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppColors.ink),
                        )
                      : Icon(
                          state.musicPlaying
                              ? Icons.equalizer
                              : Icons.play_arrow,
                          size: 13,
                          color: AppColors.ink,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mini-player expanded from the bubble: artwork + title, seek,
/// transport (shuffle/repeat included), volume, queue, fullscreen,
/// close (hides the bubble until next track/play). Spring scale +
/// fade only — no blur, lite.
class _BubbleMiniPlayer extends ConsumerStatefulWidget {
  const _BubbleMiniPlayer({
    super.key,
    required this.alignRight,
    required this.onClose,
    required this.onCollapse,
    required this.onFullscreen,
  });

  final bool alignRight;
  final VoidCallback onClose;
  final VoidCallback onCollapse;
  final VoidCallback onFullscreen;

  @override
  ConsumerState<_BubbleMiniPlayer> createState() => _BubbleMiniPlayerState();
}

class _BubbleMiniPlayerState extends ConsumerState<_BubbleMiniPlayer>
    with SingleTickerProviderStateMixin {
  bool _queueOpen = false;
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: musicBubbleAnim,
  )..forward();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pomodoroProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final notifier = ref.read(pomodoroProvider.notifier);
    final track = state.currentTrack;
    if (track == null) return const SizedBox.shrink();
    final curve = CurvedAnimation(parent: _anim, curve: Curves.easeOutBack);
    return FadeTransition(
      opacity: _anim,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.82, end: 1).animate(curve),
        alignment:
            widget.alignRight ? Alignment.bottomRight : Alignment.bottomLeft,
        child: Material(
          color: AppColors.ink,
          elevation: 14,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.lime, width: 1.5),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    DesktopTrackArtwork(track: track, size: 48),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(track.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14.5)),
                          Text(
                            state.musicLoading
                                ? (isAr
                                    ? 'نحضّرو الصوت…'
                                    : "Préparation de l'audio…")
                                : state.musicLoadFailed
                                    ? (isAr
                                        ? 'ما تخدمش الصوت — عاود'
                                        : "L'audio n'a pas démarré")
                                    : [
                                        if (track.artist.isNotEmpty)
                                          track.artist,
                                        track.isYoutube ? 'YouTube' : 'offline',
                                      ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (state.musicLoadFailed)
                      IconButton(
                        onPressed: notifier.retryMusic,
                        tooltip: isAr ? 'عاود' : 'Réessayer',
                        icon: const Icon(Icons.refresh,
                            color: AppColors.lime, size: 20),
                      ),
                    IconButton(
                      onPressed: widget.onFullscreen,
                      tooltip: isAr ? 'شاشة كاملة' : 'Plein écran',
                      icon: const Icon(Icons.open_in_full,
                          color: Colors.white, size: 20),
                    ),
                    IconButton(
                      key: const ValueKey('music-bubble-close'),
                      onPressed: widget.onClose,
                      tooltip: isAr ? 'خبّي' : 'Masquer',
                      icon: const Icon(Icons.close,
                          color: Colors.white, size: 20),
                    ),
                  ],
                ),
                _SeekSlider(state: state, compact: true),
                _TransportControls(state: state),
                Row(
                  children: [
                    Expanded(child: _VolumeControl(state: state, width: 96)),
                    IconButton(
                      onPressed: () => setState(() => _queueOpen = !_queueOpen),
                      tooltip: isAr ? 'قائمة الانتظار' : "File d'attente",
                      icon: Icon(Icons.queue_music,
                          color: _queueOpen ? AppColors.lime : Colors.white,
                          size: 22),
                    ),
                    IconButton(
                      onPressed: widget.onCollapse,
                      tooltip: isAr ? 'صغّر' : 'Réduire',
                      icon: const Icon(Icons.keyboard_arrow_down,
                          color: Colors.white, size: 24),
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: musicBubbleAnim,
                  curve: Curves.easeOutCubic,
                  child: _queueOpen
                      ? SizedBox(
                          height: 208,
                          child: DesktopQueuePanel(
                            dark: true,
                            tracks: state.queue,
                            currentIndex: state.queueIndex,
                            onPlay: notifier.playQueueIndex,
                            onReorder: notifier.reorderQueue,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Track artwork: YouTube thumbnail, phone MediaStore art, or a
/// coloured placeholder (desktop folder / picked files have no
/// embedded-artwork reader yet).
class DesktopTrackArtwork extends ConsumerWidget {
  const DesktopTrackArtwork({
    super.key,
    required this.track,
    required this.size,
    this.radius = 12,
    this.circle = false,
  });

  final MusicTrack track;
  final double size;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.teal, AppColors.pink],
        ),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
      child: Icon(Icons.music_note, color: Colors.white, size: size * 0.45),
    );
    Widget framed(Widget image) => circle
        ? ClipOval(child: image)
        : ClipRRect(borderRadius: BorderRadius.circular(radius), child: image);
    if (track.isYoutube && track.artworkUrl.isNotEmpty) {
      return framed(Image.network(
        track.artworkUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 2).round(),
        cacheHeight: (size * 2).round(),
        gaplessPlayback: true,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (context, error, stack) => placeholder,
      ));
    }
    if (track.isPhone) {
      return FutureBuilder<Uint8List?>(
        future: ref.read(pomodoroProvider.notifier).trackArtwork(track),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null || bytes.isEmpty) return placeholder;
          return framed(Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * 2).round(),
            cacheHeight: (size * 2).round(),
            gaplessPlayback: true,
            errorBuilder: (context, error, stack) => placeholder,
          ));
        },
      );
    }
    return placeholder;
  }
}

/// Blurred artwork backdrop (fullscreen player). Decoded small and
/// blurred once inside a RepaintBoundary: lite, like the mobile
/// player card.
class _BlurredArtwork extends ConsumerWidget {
  const _BlurredArtwork({required this.track});

  final MusicTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No ImageFiltered blur here: on his Fedora/Impeller OpenGLES
    // stack it rendered as solid grey blocks covering the player.
    // A darkened, scaled artwork under a heavy gradient gives the
    // same Spotify feel with plain image compositing only.
    Widget blurred(Widget image) => RepaintBoundary(
          key: ValueKey('desktop-bg-${track.key}'),
          child: Transform.scale(scale: 1.3, child: image),
        );
    const fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14506E), Color(0xFF16141A)],
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        if (track.isYoutube && track.artworkUrl.isNotEmpty)
          blurred(Image.network(
            track.artworkUrl,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
            cacheWidth: 256,
            cacheHeight: 256,
            gaplessPlayback: true,
            errorBuilder: (context, error, stack) => const SizedBox.expand(),
          ))
        else if (track.isPhone)
          FutureBuilder<Uint8List?>(
            future: ref.read(pomodoroProvider.notifier).trackArtwork(track),
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (bytes == null || bytes.isEmpty) {
                return const SizedBox.expand();
              }
              return blurred(Image.memory(
                bytes,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) =>
                    const SizedBox.expand(),
                cacheWidth: 256,
                cacheHeight: 256,
                gaplessPlayback: true,
              ));
            },
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xCC000000), Color(0xF2000000)],
            ),
          ),
        ),
      ],
    );
  }
}

/// Seek slider that does not fight the 1s position updates while
/// dragging: the seek is applied on release.
class _SeekSlider extends ConsumerStatefulWidget {
  const _SeekSlider({required this.state, this.compact = false});

  final PomodoroState state;
  final bool compact;

  @override
  ConsumerState<_SeekSlider> createState() => _SeekSliderState();
}

class _SeekSliderState extends ConsumerState<_SeekSlider> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final duration = state.musicDuration;
    final position =
        state.musicPosition > duration ? duration : state.musicPosition;
    final value = _drag ??
        (duration.inMilliseconds == 0
            ? 0.0
            : position.inMilliseconds / duration.inMilliseconds);
    final timeStyle = TextStyle(
      color: Colors.white.withValues(alpha: 0.75),
      fontSize: 12,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        Text(_fmt(position), style: timeStyle),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppColors.lime,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.25),
              thumbColor: AppColors.lime,
              overlayColor: AppColors.lime.withValues(alpha: 0.2),
              trackHeight: widget.compact ? 3 : 4,
              thumbShape: RoundSliderThumbShape(
                  enabledThumbRadius: widget.compact ? 6 : 8),
            ),
            child: Slider(
              value: value.clamp(0.0, 1.0),
              onChanged: duration.inMilliseconds == 0
                  ? null
                  : (v) => setState(() => _drag = v),
              onChangeEnd: duration.inMilliseconds == 0
                  ? null
                  : (v) {
                      setState(() => _drag = null);
                      ref.read(pomodoroProvider.notifier).seekMusic(Duration(
                          milliseconds: (v * duration.inMilliseconds).round()));
                    },
            ),
          ),
        ),
        Text(duration == Duration.zero ? '--:--' : _fmt(duration),
            style: timeStyle),
      ],
    );
  }
}

class _TransportControls extends ConsumerWidget {
  const _TransportControls({required this.state, this.big = false});

  final PomodoroState state;
  final bool big;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final notifier = ref.read(pomodoroProvider.notifier);
    final playSize = big ? 72.0 : 48.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: notifier.toggleShuffle,
          tooltip: isAr ? 'عشوائي' : 'Aléatoire',
          icon: Icon(Icons.shuffle,
              color: state.shuffle
                  ? AppColors.lime
                  : Colors.white.withValues(alpha: 0.55),
              size: big ? 26 : 21),
        ),
        IconButton(
          onPressed:
              state.hasMusicQueue ? () => notifier.previousTrack() : null,
          tooltip: isAr ? 'اللي قبلها' : 'Précédent',
          icon: Icon(Icons.skip_previous,
              color: Colors.white, size: big ? 40 : 30),
        ),
        SizedBox(width: big ? 14 : 8),
        SizedBox(
          width: playSize,
          height: playSize,
          child: FilledButton(
            onPressed:
                state.hasMusicQueue ? () => notifier.toggleMusic() : null,
            style: FilledButton.styleFrom(
              shape: const CircleBorder(),
              backgroundColor: AppColors.lime,
              foregroundColor: AppColors.ink,
              padding: EdgeInsets.zero,
            ),
            child: state.musicLoading
                ? SizedBox(
                    width: playSize * 0.42,
                    height: playSize * 0.42,
                    child: const CircularProgressIndicator(
                        strokeWidth: 3, color: AppColors.ink),
                  )
                : Icon(state.musicPlaying ? Icons.pause : Icons.play_arrow,
                    size: playSize * 0.55),
          ),
        ),
        SizedBox(width: big ? 14 : 8),
        IconButton(
          onPressed: state.hasMusicQueue ? () => notifier.nextTrack() : null,
          tooltip: isAr ? 'اللي بعدها' : 'Suivant',
          icon: Icon(Icons.skip_next, color: Colors.white, size: big ? 40 : 30),
        ),
        IconButton(
          onPressed: notifier.cycleRepeatMode,
          tooltip: isAr ? 'تكرار' : 'Répéter',
          icon: Icon(
              state.repeatMode == MusicRepeatMode.one
                  ? Icons.repeat_one
                  : Icons.repeat,
              color: state.repeatMode == MusicRepeatMode.off
                  ? Colors.white.withValues(alpha: 0.55)
                  : AppColors.lime,
              size: big ? 26 : 21),
        ),
      ],
    );
  }
}

class _VolumeControl extends ConsumerStatefulWidget {
  const _VolumeControl({required this.state, this.width = 110});

  final PomodoroState state;
  final double width;

  @override
  ConsumerState<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends ConsumerState<_VolumeControl> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final volume = _drag ?? widget.state.musicVolume;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: isAr ? 'الصوت (↑/↓)' : 'Volume (↑/↓)',
          onPressed: () => ref
              .read(pomodoroProvider.notifier)
              .setMusicVolume(volume > 0 ? 0 : 0.8),
          icon: Icon(
              volume == 0
                  ? Icons.volume_off_outlined
                  : volume < 0.5
                      ? Icons.volume_down_outlined
                      : Icons.volume_up_outlined,
              color: Colors.white.withValues(alpha: 0.8),
              size: 21),
        ),
        SizedBox(
          width: widget.width,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppColors.lime,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.25),
              thumbColor: AppColors.lime,
              overlayColor: AppColors.lime.withValues(alpha: 0.2),
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: volume.clamp(0.0, 1.0),
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) {
                setState(() => _drag = null);
                ref.read(pomodoroProvider.notifier).setMusicVolume(v);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The fixed bottom bar: artwork + title (click = fullscreen),
/// transport + seek in the centre, queue / volume / expand right.
class _DesktopPlayerBar extends ConsumerWidget {
  const _DesktopPlayerBar({super.key, required this.onExpand});

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pomodoroProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final track = state.currentTrack;
    if (track == null) return const SizedBox.shrink();
    return Material(
      color: isDark ? const Color(0xFF1D1A24) : AppColors.ink,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
                color: isDark ? AppColors.lime : AppColors.teal, width: 2),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showVolume = constraints.maxWidth >= 1500;
            final showQueueLabel = constraints.maxWidth >= 1700;
            return Row(
              children: [
                // Artwork + title: click opens the fullscreen player.
                Flexible(
                  flex: 3,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: onExpand,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DesktopTrackArtwork(track: track, size: 54),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(track.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15)),
                                Text(
                                  state.musicLoading
                                      ? (isAr
                                          ? 'نحضّرو الصوت…'
                                          : "Préparation de l'audio…")
                                      : state.musicLoadFailed
                                          ? (isAr
                                              ? 'ما تخدمش الصوت — اضغط باش تعاود'
                                              : "L'audio n'a pas démarré")
                                          : [
                                              if (track.artist.isNotEmpty)
                                                track.artist,
                                              track.isYoutube
                                                  ? 'YouTube'
                                                  : 'offline',
                                            ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.65),
                                      fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          if (state.musicPlaying)
                            const Padding(
                              padding: EdgeInsetsDirectional.only(start: 8),
                              child: Icon(Icons.equalizer,
                                  color: AppColors.lime, size: 19),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                // Transport + seek, centred like Spotify.
                Flexible(
                  flex: 5,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _TransportControls(state: state),
                        _SeekSlider(state: state, compact: true),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 3,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (state.musicLoadFailed)
                        TextButton.icon(
                          onPressed:
                              ref.read(pomodoroProvider.notifier).retryMusic,
                          icon: const Icon(Icons.refresh, size: 17),
                          label: Text(isAr ? 'عاود' : 'Réessayer'),
                          style: TextButton.styleFrom(
                              foregroundColor: AppColors.lime),
                        ),
                      IconButton(
                        onPressed: onExpand,
                        tooltip: isAr ? 'قائمة الانتظار' : "File d'attente",
                        icon: const Icon(Icons.queue_music,
                            color: Colors.white, size: 23),
                      ),
                      if (showQueueLabel)
                        Text(isAr ? 'الانتظار' : "File d'attente",
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 13)),
                      if (showVolume) _VolumeControl(state: state),
                      IconButton(
                        onPressed: onExpand,
                        tooltip: isAr ? 'شاشة كاملة' : 'Plein écran',
                        icon: const Icon(Icons.open_in_full,
                            color: Colors.white, size: 21),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Drag-drop queue list. Used by the fullscreen player (dark glass)
/// and the desktop Musique page (card). [tracks] is the active
/// queue; when nothing has been played yet the Musique page passes
/// the playlist instead so the panel is never a dead end.
class DesktopQueuePanel extends ConsumerWidget {
  const DesktopQueuePanel({
    super.key,
    required this.tracks,
    required this.currentIndex,
    required this.onPlay,
    required this.onReorder,
    this.dark = false,
    this.title,
    this.subtitle,
  });

  final List<MusicTrack> tracks;
  final int? currentIndex;
  final ValueChanged<int> onPlay;
  final void Function(int oldIndex, int newIndex) onReorder;

  /// Dark glass styling for the fullscreen player.
  final bool dark;
  final String? title;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pomodoroProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDarkTheme = Theme.of(context).brightness == Brightness.dark;
    final onDark = dark || isDarkTheme;
    final textColor = onDark ? Colors.white : AppColors.ink;
    final mutedColor =
        onDark ? Colors.white.withValues(alpha: 0.6) : AppColors.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Row(
            children: [
              Icon(Icons.queue_music, color: textColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title ?? (isAr ? 'قائمة الانتظار' : "File d'attente"),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 15.5),
                ),
              ),
              Text('${tracks.length}',
                  style: TextStyle(color: mutedColor, fontSize: 13)),
            ],
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(subtitle!,
                style: TextStyle(color: mutedColor, fontSize: 12)),
          ),
        Expanded(
          child: tracks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      isAr
                          ? 'القائمة فارغة. شغّل أغنية وتظهر هنا.'
                          : 'La file est vide. Lance un morceau, elle apparaît ici.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: mutedColor, height: 1.45),
                    ),
                  ),
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                  itemCount: tracks.length,
                  onReorderItem: onReorder,
                  itemBuilder: (context, i) {
                    final track = tracks[i];
                    final isCurrent = i == currentIndex;
                    // Stable identity for drag reorder; occurrence
                    // suffix keeps duplicate tracks unique.
                    final occurrence =
                        tracks.take(i).where((t) => t.key == track.key).length;
                    return Padding(
                      key: ValueKey('queue-${track.key}-$occurrence'),
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Material(
                        color: isCurrent
                            ? (dark
                                ? Colors.white.withValues(alpha: 0.14)
                                : AppColors.lime.withValues(alpha: 0.35))
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => onPlay(i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 26,
                                  child: isCurrent && state.musicPlaying
                                      ? const Icon(Icons.equalizer,
                                          color: AppColors.lime, size: 18)
                                      : Text('${i + 1}',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                              color: mutedColor, fontSize: 13)),
                                ),
                                DesktopTrackArtwork(
                                    track: track, size: 40, radius: 10),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(track.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              color: textColor,
                                              fontWeight: isCurrent
                                                  ? FontWeight.bold
                                                  : FontWeight.w600,
                                              fontSize: 14)),
                                      Text(
                                        track.artist.isNotEmpty
                                            ? track.artist
                                            : track.isYoutube
                                                ? 'YouTube'
                                                : (isAr
                                                    ? 'من المجلّد'
                                                    : 'Depuis le dossier'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: mutedColor, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                if (track.durationMs > 0)
                                  Text(_fmt(track.duration),
                                      style: TextStyle(
                                          color: mutedColor, fontSize: 12.5)),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 8),
                                    child: Icon(Icons.drag_handle,
                                        color: mutedColor, size: 20),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Spotify-style fullscreen player: blurred artwork, spinning disc,
/// big controls, queue on the right. Échap or the collapse button
/// returns to the bar (handled by [DesktopPlayerShell]).
class _DesktopFullscreenPlayer extends ConsumerStatefulWidget {
  const _DesktopFullscreenPlayer({super.key, required this.onCollapse});

  final VoidCallback onCollapse;

  @override
  ConsumerState<_DesktopFullscreenPlayer> createState() =>
      _DesktopFullscreenPlayerState();
}

class _DesktopFullscreenPlayerState
    extends ConsumerState<_DesktopFullscreenPlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pomodoroProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final track = state.currentTrack;
    if (track == null) return const SizedBox.shrink();
    // Spin only while actually playing; pause freezes the disc.
    // Synced post-frame: starting/stopping the controller notifies
    // listeners, which must not happen during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (state.musicPlaying && !_spin.isAnimating) {
        _spin.repeat();
      } else if (!state.musicPlaying && _spin.isAnimating) {
        _spin.stop();
      }
    });
    final notifier = ref.read(pomodoroProvider.notifier);
    return Material(
      color: AppColors.ink,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _BlurredArtwork(track: track),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 700;
                final showQueue = constraints.maxWidth >= 980;
                final queueWidth = constraints.maxWidth >= 1280 ? 360.0 : 310.0;
                final discSize = math.max(
                    96.0,
                    math.min(
                        400.0,
                        math.min(
                            constraints.maxHeight * 0.36,
                            constraints.maxWidth -
                                (showQueue ? queueWidth : 0) -
                                (narrow ? 84 : 160))));
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: narrow
                            ? const EdgeInsets.fromLTRB(20, 14, 20, 18)
                            : const EdgeInsets.fromLTRB(36, 18, 24, 24),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  onPressed: widget.onCollapse,
                                  tooltip:
                                      isAr ? 'سكّر (Échap)' : 'Réduire (Échap)',
                                  icon: const Icon(Icons.keyboard_arrow_down,
                                      color: Colors.white, size: 30),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isAr ? 'يخدم توا' : 'Lecture en cours',
                                  style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.8),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14),
                                ),
                                const Spacer(),
                                if (!narrow)
                                  Text(
                                    isAr
                                        ? 'Espace · ←/→ · ↑/↓'
                                        : 'Espace · ←/→ · ↑/↓',
                                    style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.55),
                                        fontSize: 12.5),
                                  ),
                              ],
                            ),
                            const Spacer(),
                            // Spinning disc: artwork in a vinyl ring.
                            RepaintBoundary(
                              child: AnimatedBuilder(
                                animation: _spin,
                                builder: (context, child) => Transform.rotate(
                                  angle: _spin.value * math.pi * 2,
                                  child: child,
                                ),
                                child: Container(
                                  width: discSize,
                                  height: discSize,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFF111014),
                                    border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.18),
                                        width: 2),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.55),
                                        blurRadius: 42,
                                        offset: const Offset(0, 18),
                                      ),
                                    ],
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      DesktopTrackArtwork(
                                        track: track,
                                        size: discSize * 0.86,
                                        circle: true,
                                      ),
                                      Container(
                                        width: discSize * 0.16,
                                        height: discSize * 0.16,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: AppColors.ink,
                                          border: Border.all(
                                              color: AppColors.lime, width: 2),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 26),
                            Text(track.name,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 27)),
                            const SizedBox(height: 4),
                            Text(
                              [
                                if (track.artist.isNotEmpty) track.artist,
                                if (track.album.isNotEmpty) track.album,
                                track.isYoutube ? 'YouTube' : 'offline',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.7),
                                  fontSize: 15),
                            ),
                            if (state.musicLoadFailed)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: TextButton.icon(
                                  onPressed: notifier.retryMusic,
                                  icon: const Icon(Icons.refresh, size: 18),
                                  label: Text(isAr
                                      ? 'ما تخدمش الصوت — عاود'
                                      : "L'audio n'a pas démarré — réessayer"),
                                  style: TextButton.styleFrom(
                                      foregroundColor: AppColors.lime),
                                ),
                              ),
                            const Spacer(),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 680),
                              child: Column(
                                children: [
                                  _SeekSlider(state: state),
                                  const SizedBox(height: 6),
                                  if (narrow) ...[
                                    _TransportControls(state: state, big: true),
                                    _VolumeControl(state: state, width: 120),
                                  ] else
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        _TransportControls(
                                            state: state, big: true),
                                        const SizedBox(width: 18),
                                        _VolumeControl(
                                            state: state, width: 120),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (showQueue)
                      Container(
                        width: queueWidth,
                        margin: const EdgeInsets.fromLTRB(0, 18, 18, 18),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.38),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16)),
                        ),
                        child: DesktopQueuePanel(
                          dark: true,
                          tracks: state.queue,
                          currentIndex: state.queueIndex,
                          onPlay: notifier.playQueueIndex,
                          onReorder: notifier.reorderQueue,
                          subtitle: isAr
                              ? 'اسحب ≡ باش تبدّل الترتيب'
                              : 'Glisse ≡ pour réordonner',
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
