import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';

/// Light V3 animations on the current design (plan 19, 2026-12-21).
///
/// Golden rules kept everywhere in this file:
/// - transform + opacity only, no layout animation except the small
///   [AnimatedExpand] height spring on short sections;
/// - zero new packages, Flutter built-ins only;
/// - every animated region sits in its own [RepaintBoundary];
/// - reduced motion (`disableAnimations`) = instant, no animation;
/// - blur is limited to ONE card at a time ([FadeSlideIn.blur]),
///   never on lists or large surfaces; no glass, no shaders,
///   no particles, no infinite background animation (shimmer only
///   while loading, splash/toast/theme-reveal are one-shot).

bool reducedMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// BlurFade entrance: opacity + 10px translate, staggered 30ms for
/// the first 6 list items only (the rest appear instantly so scroll
/// never waits). [blur] adds a short 4px blur — use it on a single
/// hero card per screen, never on list items.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.blur = false,
  });

  final Widget child;
  final int index;
  final bool blur;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    if (widget.index >= 6 || reducedMotion(context)) return;
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _controller = controller;
    _delay = Timer(Duration(milliseconds: widget.index * 30), () {
      if (mounted) controller.forward();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          final t = Curves.easeOutCubic.transform(controller.value);
          Widget result = Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 10 * (1 - t)),
              child: child,
            ),
          );
          if (widget.blur && t < 1) {
            result = ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 4 * (1 - t),
                sigmaY: 4 * (1 - t),
              ),
              child: result,
            );
          }
          return result;
        },
        child: widget.child,
      ),
    );
  }
}

/// Shimmer skeleton list shown instead of a spinner while loading
/// (cours / notes / clubs). One moving gradient on a small surface,
/// stops with the loading state; static grey under reduced motion.
class ShimmerList extends StatefulWidget {
  const ShimmerList({super.key, this.count = 3, this.height = 88});

  final int count;
  final double height;

  @override
  State<ShimmerList> createState() => _ShimmerListState();
}

class _ShimmerListState extends State<ShimmerList>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null || reducedMotion(context)) return;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF26222E) : const Color(0xFFEDE6D6);
    final highlight =
        isDark ? const Color(0xFF373142) : const Color(0xFFF8F3E6);
    final controller = _controller;

    Widget card(double t) {
      return Container(
        height: widget.height,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment(-1 + 2 * t, 0),
            end: Alignment(1 + 2 * t, 0),
            colors: [base, highlight, base],
            stops: const [0.25, 0.5, 0.75],
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 140,
              height: 14,
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: 90,
              height: 12,
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ],
        ),
      );
    }

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: controller == null
            ? Column(children: [for (var i = 0; i < widget.count; i++) card(0)])
            : AnimatedBuilder(
                animation: controller,
                builder: (context, _) => Column(
                  children: [
                    for (var i = 0; i < widget.count; i++)
                      card(controller.value),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Expand/collapse for short sections (Plus, matière detail):
/// height + opacity spring instead of a jump. Instant under
/// reduced motion.
class AnimatedExpand extends StatelessWidget {
  const AnimatedExpand({
    super.key,
    required this.expanded,
    required this.child,
  });

  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reducedMotion(context)) {
      return expanded ? child : const SizedBox.shrink();
    }
    return RepaintBoundary(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: expanded ? 1 : 0,
          child: expanded ? child : const SizedBox(width: double.infinity),
        ),
      ),
    );
  }
}

/// Progress bar that fills with a one-shot tween (présence,
/// moyenne, next-course). Transform-free: only the bar value moves.
class AnimatedProgress extends StatelessWidget {
  const AnimatedProgress({
    super.key,
    required this.value,
    required this.color,
    required this.backgroundColor,
    this.minHeight = 8,
  });

  final double value;
  final Color color;
  final Color backgroundColor;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final target = value.clamp(0.0, 1.0);
    if (reducedMotion(context)) {
      return _bar(target);
    }
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: target),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => _bar(v),
      ),
    );
  }

  Widget _bar(double v) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: v,
        minHeight: minHeight,
        backgroundColor: backgroundColor,
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }
}

/// Counting number (moyenne, countdown): tabular figures so the
/// digits do not dance while counting.
class TickerNumber extends StatelessWidget {
  const TickerNumber({
    super.key,
    required this.value,
    this.decimals = 2,
    this.style,
  });

  final double value;
  final int decimals;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final effective = (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    String fmt(double v) => v.toStringAsFixed(decimals);
    if (reducedMotion(context)) {
      return Text(fmt(value),
          textDirection: TextDirection.ltr, style: effective);
    }
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Text(
          fmt(v),
          textDirection: TextDirection.ltr,
          style: effective,
        ),
      ),
    );
  }
}

/// Sliding toast: friendly message slides up from the bottom and
/// back, replacing the static snackbar look. One at a time; a new
/// toast replaces the previous one.
OverlayEntry? _activeToast;

void showAppToast(BuildContext context, String message) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  _activeToast?.remove();
  _activeToast = null;
  final reduced = reducedMotion(context);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _ToastView(
      message: message,
      reduced: reduced,
      onDone: () {
        if (_activeToast == entry) _activeToast = null;
        entry.remove();
      },
    ),
  );
  _activeToast = entry;
  overlay.insert(entry);
}

class _ToastView extends StatefulWidget {
  const _ToastView({
    required this.message,
    required this.reduced,
    required this.onDone,
  });

  final String message;
  final bool reduced;
  final VoidCallback onDone;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.reduced ? 1 : 320),
  );
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _timer = Timer(const Duration(milliseconds: 2600), _leave);
  }

  void _leave() {
    if (_leaving || !mounted) return;
    _leaving = true;
    _controller.reverse().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Positioned(
      left: 20,
      right: 20,
      bottom: 104,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(_controller.value);
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, 24 * (1 - t)),
                child: child,
              ),
            );
          },
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: _leave,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cream : AppColors.ink,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  widget.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isDark ? AppColors.ink : AppColors.cream,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Splash logo-line: the MC mark draws itself in 500ms
/// (CustomPainter + cached PathMetrics, Threads technique), then
/// fades into the app. One-shot, zero assets. Under reduced motion
/// it shows the finished mark briefly and fades.
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  bool get _reduced => WidgetsBinding
      .instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  @override
  void initState() {
    super.initState();
    if (_reduced) {
      _controller.value = 1;
      Timer(const Duration(milliseconds: 250), widget.onDone);
    } else {
      _controller.forward().whenComplete(widget.onDone);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            // 0-500ms: line draws; 500-700ms: whole splash fades out.
            final v = _controller.value;
            final draw = (v / (500 / 700)).clamp(0.0, 1.0);
            final fade =
                v <= 500 / 700 ? 1.0 : 1 - (v - 500 / 700) / (200 / 700);
            return IgnorePointer(
              child: Opacity(
                opacity: fade.clamp(0.0, 1.0),
                child: ColoredBox(
                  color: dark ? AppColors.ink : AppColors.cream,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          size: const Size(132, 84),
                          painter: _LogoLinePainter(
                            progress: Curves.easeInOut.transform(draw),
                            color: dark ? AppColors.lime : AppColors.teal,
                            accent: AppColors.pink,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Opacity(
                          opacity: draw,
                          child: Text(
                            'Mon Campus',
                            style: TextStyle(
                              color: dark ? AppColors.cream : AppColors.ink,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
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
    );
  }
}

class _LogoLinePainter extends CustomPainter {
  _LogoLinePainter({
    required this.progress,
    required this.color,
    required this.accent,
  });

  final double progress;
  final Color color;
  final Color accent;

  // Cached once: the MC strokes in a 132x84 box.
  static final Path _mark = _buildMark();

  static Path _buildMark() {
    final path = Path()
      // M
      ..moveTo(8, 76)
      ..lineTo(8, 8)
      ..lineTo(34, 48)
      ..lineTo(60, 8)
      ..lineTo(60, 76)
      // C (open arc)
      ..moveTo(124, 22)
      ..cubicTo(112, 6, 84, 4, 78, 30)
      ..cubicTo(73, 52, 84, 78, 104, 78)
      ..cubicTo(114, 78, 121, 72, 124, 64);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = _mark.computeMetrics().toList();
    var total = 0.0;
    for (final m in metrics) {
      total += m.length;
    }
    var remaining = total * progress;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    for (var i = 0; i < metrics.length && remaining > 0; i++) {
      final m = metrics[i];
      final take = math.min(remaining, m.length);
      paint.color = i == 0 ? color : accent;
      canvas.drawPath(m.extractPath(0, take), paint);
      remaining -= take;
    }
  }

  @override
  bool shouldRepaint(_LogoLinePainter old) =>
      old.progress != progress || old.color != color;
}

/// Circular theme reveal: snapshot the current screen (pixelRatio 1,
/// cheap), switch the theme underneath, then open a circular hole
/// in the snapshot from the tap point. One-shot clip, no blur.
/// Falls back to a plain switch if the snapshot fails or reduced
/// motion is on.
class ThemeReveal {
  ThemeReveal._();

  /// Wrap the app content in a RepaintBoundary with this key.
  static final GlobalKey boundaryKey = GlobalKey();

  static Future<void> switchWithReveal(
    BuildContext context, {
    required Offset origin,
    required VoidCallback switchTheme,
  }) async {
    if (reducedMotion(context)) {
      switchTheme();
      return;
    }
    final boundary = boundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (boundary == null || overlay == null || boundary.debugNeedsPaint) {
      switchTheme();
      return;
    }
    ui.Image image;
    try {
      image = await boundary.toImage(pixelRatio: 1);
    } catch (_) {
      switchTheme();
      return;
    }
    if (!context.mounted) {
      image.dispose();
      switchTheme();
      return;
    }
    switchTheme();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _ThemeRevealView(
        image: image,
        origin: origin,
        onDone: () {
          entry.remove();
          image.dispose();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class _ThemeRevealView extends StatefulWidget {
  const _ThemeRevealView({
    required this.image,
    required this.origin,
    required this.onDone,
  });

  final ui.Image image;
  final Offset origin;
  final VoidCallback onDone;

  @override
  State<_ThemeRevealView> createState() => _ThemeRevealViewState();
}

class _ThemeRevealViewState extends State<_ThemeRevealView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxRadius = math.sqrt(
      math.pow(math.max(widget.origin.dx, size.width - widget.origin.dx), 2) +
          math.pow(
              math.max(widget.origin.dy, size.height - widget.origin.dy), 2),
    );
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = Curves.easeInOutCubic.transform(_controller.value);
            return ClipPath(
              clipper: _HoleClipper(
                center: widget.origin,
                radius: maxRadius * t,
              ),
              child: RawImage(
                image: widget.image,
                width: size.width,
                height: size.height,
                fit: BoxFit.fill,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Rect minus a growing circle: the old theme stays visible outside
/// the circle, the new theme is revealed inside it.
class _HoleClipper extends CustomClipper<Path> {
  const _HoleClipper({required this.center, required this.radius});

  final Offset center;
  final double radius;

  @override
  Path getClip(Size size) {
    return Path()
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;
  }

  @override
  bool shouldReclip(_HoleClipper old) =>
      old.radius != radius || old.center != center;
}
