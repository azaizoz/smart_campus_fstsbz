import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../../features/auth/auth_provider.dart';
import '../../features/pomodoro/pomodoro_provider.dart';
import 'v3_widgets.dart';

/// Onglets étudiant Design V3 — six (Plus inclus, demande utilisateur),
/// pas de QR ici (le QR « Présence » vit uniquement en haut de l'Accueil).
enum AppTab { accueil, timetable, notes, clubs, focus, plus }

class _TabSpec {
  const _TabSpec(
      this.tab, this.filled, this.outlined, this.fr, this.ar, this.route);
  final AppTab tab;
  final IconData filled;
  final IconData outlined;
  final String fr;
  final String ar;
  final String route;
}

const _tabs = [
  _TabSpec(AppTab.accueil, Icons.home_rounded, Icons.home_outlined, 'Accueil',
      'الرئيسية', '/accueil'),
  _TabSpec(AppTab.timetable, Icons.calendar_month_rounded,
      Icons.calendar_month_outlined, 'Emploi', 'الجدول', '/timetable'),
  _TabSpec(AppTab.notes, Icons.bar_chart_rounded, Icons.bar_chart_outlined,
      'Notes', 'النتائج', '/matieres'),
  _TabSpec(AppTab.clubs, Icons.groups_rounded, Icons.groups_outlined, 'Clubs',
      'النوادي', '/clubs'),
  _TabSpec(AppTab.focus, Icons.center_focus_strong_rounded,
      Icons.center_focus_weak_outlined, 'Focus', 'تركيز', '/pomodoro'),
  _TabSpec(AppTab.plus, Icons.grid_view_rounded, Icons.grid_view_outlined,
      'Plus', 'المزيد', '/plus'),
];

/// Barre basse Design V3, forme exacte type Spotify : pilule de verre
/// clair flottante, détachée des bords, extrémités entièrement
/// arrondies, transparente sans fond coloré — le contenu derrière
/// reste visible flouté. La bulle active liquide glisse et s'étire
/// avec un ressort ; icône duotone remplie + libellé teintés de la
/// couleur primaire, les autres en outline discret.
///
/// Coût : un BackdropFilter sur cette petite zone fixe (+ un sur le
/// mini-lecteur), RepaintBoundary, animation transform/opacity.
class AppBottomNav extends ConsumerStatefulWidget {
  const AppBottomNav({super.key, required this.current});

  final AppTab current;

  @override
  ConsumerState<AppBottomNav> createState() => _AppBottomNavState();
}

class _AppBottomNavState extends ConsumerState<AppBottomNav>
    with SingleTickerProviderStateMixin {
  static int _lastIndex = 0;

  late final AnimationController _bubble = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late double _from;
  late double _to;

  @override
  void initState() {
    super.initState();
    _to = widget.current.index.toDouble();
    _from = _lastIndex.toDouble();
    _lastIndex = widget.current.index;
    if (_from != _to) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _bubble.forward(from: 0);
      });
    } else {
      _bubble.value = 1;
    }
  }

  @override
  void dispose() {
    _bubble.dispose();
    super.dispose();
  }

  BoxDecoration _glass(McTokens tokens) {
    final dark = tokens.dark;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? [
                Colors.white.withValues(alpha: 0.13),
                Colors.white.withValues(alpha: 0.05),
              ]
            : [
                Colors.white.withValues(alpha: 0.62),
                Colors.white.withValues(alpha: 0.38),
              ],
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: 0.24)
            : Colors.white.withValues(alpha: 0.85),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.5 : 0.14),
          blurRadius: 28,
          offset: const Offset(0, 12),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final tokens = McTokens.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return RepaintBoundary(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.current != AppTab.focus)
                _MiniPlayer(glass: _glass(tokens)),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    height: 64,
                    decoration: _glass(tokens),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final itemWidth = constraints.maxWidth / _tabs.length;
                        double visual(double index) =>
                            rtl ? (_tabs.length - 1 - index) : index;
                        return Stack(
                          children: [
                            AnimatedBuilder(
                              animation: _bubble,
                              builder: (context, _) {
                                final raw = reduce ? 1.0 : _bubble.value;
                                final t = Curves.easeOutBack
                                    .transform(raw.clamp(0.0, 1.0));
                                final pos = _from + (_to - _from) * t;
                                final stretch = reduce
                                    ? 0.0
                                    : math.sin(raw * math.pi) *
                                        math.min(
                                            22.0, (_to - _from).abs() * 9.0);
                                final width = itemWidth - 6 + stretch;
                                final left = visual(pos) * itemWidth +
                                    (itemWidth - width) / 2;
                                return Positioned(
                                  left: left,
                                  top: 6,
                                  bottom: 6,
                                  width: width,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Colors.white.withValues(
                                              alpha: tokens.dark ? 0.22 : 0.85),
                                          tokens.primary
                                              .withValues(alpha: 0.20),
                                        ],
                                      ),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                            alpha: tokens.dark ? 0.35 : 0.9),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: tokens.primary
                                              .withValues(alpha: 0.28),
                                          blurRadius: 18,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                            Row(
                              children: [
                                for (final spec in _tabs)
                                  Expanded(
                                    child: _NavItem(
                                      spec: spec,
                                      label: isAr ? spec.ar : spec.fr,
                                      active: spec.tab == widget.current,
                                      onTap: () {
                                        if (spec.tab != widget.current) {
                                          context.go(spec.route);
                                        }
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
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
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.spec,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final _TabSpec spec;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    final color = active ? tokens.primary : tokens.muted;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: SizedBox(
          height: 64,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: active ? 1.12 : 1.0,
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: DuotoneIcon(
                    key: ValueKey(active),
                    filled: spec.filled,
                    outlined: spec.outlined,
                    size: 22,
                    active: active,
                    color: active ? tokens.primary : tokens.muted,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: TextStyle(
                  color: color,
                  fontSize: 9.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  height: 1.1,
                ),
                child:
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mini-lecteur verre au-dessus de la barre, comme la capture Spotify :
/// pochette ronde, titre/artiste, barres EQ mint, play/pause, suivant.
/// Réutilise l'état Pomodoro/musique existant ; tap ouvre Musique.
class _MiniPlayer extends ConsumerWidget {
  const _MiniPlayer({required this.glass});

  final BoxDecoration glass;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(
      pomodoroProvider.select(
        (s) => (
          name: s.currentTrack?.name,
          artist: s.currentTrack?.artist ?? '',
          artwork: s.currentTrack?.artworkUrl ?? '',
          playing: s.musicPlaying,
          loading: s.musicLoading,
        ),
      ),
    );
    if (track.name == null) return const SizedBox.shrink();
    final tokens = McTokens.of(context);
    final notifier = ref.read(pomodoroProvider.notifier);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: 58,
            decoration: glass,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => context.go('/pomodoro?tab=musique'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    ClipOval(
                      child: track.artwork.isNotEmpty
                          ? Image.network(
                              track.artwork,
                              width: 42,
                              height: 42,
                              fit: BoxFit.cover,
                              cacheWidth: 96,
                              errorBuilder: (_, __, ___) =>
                                  _artworkFallback(tokens),
                            )
                          : _artworkFallback(tokens),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.name!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.text,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          if (track.artist.isNotEmpty)
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.muted,
                                fontSize: 11.5,
                                height: 1.15,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (track.playing) ...[
                      _EqBars(color: tokens.accent),
                      const SizedBox(width: 4),
                    ],
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: track.playing ? 'Pause' : 'Lecture',
                      onPressed:
                          track.loading ? null : () => notifier.toggleMusic(),
                      icon: track.loading
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: tokens.primary,
                              ),
                            )
                          : Icon(
                              track.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: tokens.text,
                              size: 28,
                            ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Suivant',
                      onPressed: () => notifier.nextTrack(),
                      icon: Icon(
                        Icons.skip_next_rounded,
                        color: tokens.text,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _artworkFallback(McTokens tokens) {
    return Container(
      width: 42,
      height: 42,
      color: tokens.primary.withValues(alpha: 0.16),
      child: Icon(Icons.music_note_rounded, color: tokens.primary, size: 22),
    );
  }
}

/// Trois barres EQ mint animées, visibles quand la musique joue.
class _EqBars extends StatefulWidget {
  const _EqBars({required this.color});

  final Color color;

  @override
  State<_EqBars> createState() => _EqBarsState();
}

class _EqBarsState extends State<_EqBars> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      return const SizedBox.shrink();
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 3.5,
                  height: 6 +
                      11 *
                          (0.5 +
                              0.5 *
                                  math.sin(_controller.value * math.pi * 2 +
                                      i * 1.4)),
                  margin: const EdgeInsets.only(right: 2.5),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
