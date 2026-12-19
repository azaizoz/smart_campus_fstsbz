import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Design V3 shared components (preview mon-campus-design-v3-preview).
///
/// Cost rules from the conception: transform/opacity only, every
/// animated zone in a RepaintBoundary, no live blur on lists — the
/// only BackdropFilters in the app are the floating glass navigation
/// and mini-player. Glass tiles are pre-rendered gradients over a
/// transparent fill, so they cost one paint.

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Premium filled rounded duotone glyph: the filled shape in the
/// primary colour with the outline pass in a soft tint on top, which
/// reads as a designed two-tone icon. Inactive is a quiet outline.
class DuotoneIcon extends StatelessWidget {
  const DuotoneIcon({
    super.key,
    required this.filled,
    required this.outlined,
    this.size = 24,
    this.active = true,
    this.color,
  });

  final IconData filled;
  final IconData outlined;
  final double size;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    if (!active) {
      return Icon(outlined, size: size, color: color ?? tokens.muted);
    }
    final base = color ?? tokens.primary;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(filled, size: size, color: base),
          Icon(
            outlined,
            size: size,
            color: (tokens.dark ? Colors.black : Colors.white)
                .withValues(alpha: 0.38),
          ),
        ],
      ),
    );
  }
}

/// Clear glass icon tile: transparent fill (no background colour),
/// luminous border, top highlight, duotone glyph in the primary.
/// The surface behind shows through.
class GlassIconTile extends StatelessWidget {
  const GlassIconTile({
    super.key,
    required this.filled,
    required this.outlined,
    this.size = 56,
    this.iconSize = 27,
    this.radius = 18,
  });

  final IconData filled;
  final IconData outlined;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    final dark = tokens.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [
                  Colors.white.withValues(alpha: 0.10),
                  Colors.white.withValues(alpha: 0.02),
                ]
              : [
                  Colors.white.withValues(alpha: 0.55),
                  Colors.white.withValues(alpha: 0.08),
                ],
        ),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.9),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 1,
            left: 6,
            right: 6,
            height: size * 0.42,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(radius - 2),
                  bottom: const Radius.circular(999),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: dark ? 0.14 : 0.5),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: DuotoneIcon(
              filled: filled,
              outlined: outlined,
              size: iconSize,
            ),
          ),
        ],
      ),
    );
  }
}

/// BlurFade entrance (flutterfx-inspired, native): opacity +
/// translate with a brief bounded blur that ends at zero. Stagger
/// with [index] (30 ms steps, capped). Honours reduce-motion.
class BlurFade extends StatefulWidget {
  const BlurFade({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  State<BlurFade> createState() => _BlurFadeState();
}

class _BlurFadeState extends State<BlurFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    final delay = Duration(milliseconds: math.min(widget.index, 8) * 30);
    Future<void>.delayed(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduceMotion(context)) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, child) {
          final t = _t.value;
          if (t >= 1) return child!;
          final blur = 6 * (1 - t);
          Widget w = Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 14 * (1 - t)),
              child: child,
            ),
          );
          if (blur > 0.1) {
            w = ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: w,
            );
          }
          return w;
        },
        child: widget.child,
      ),
    );
  }
}

/// Border beam for the hero card: a mint-tipped light segment travels
/// the rounded border. CustomPainter + RepaintBoundary; static when
/// reduce-motion is on.
class BorderBeam extends StatefulWidget {
  const BorderBeam({super.key, required this.child, this.radius = 24});

  final Widget child;
  final double radius;

  @override
  State<BorderBeam> createState() => _BorderBeamState();
}

class _BorderBeamState extends State<BorderBeam>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    return RepaintBoundary(
      child: Stack(
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  painter: _BeamPainter(
                    progress: _controller.value,
                    radius: widget.radius,
                    color: tokens.primary,
                    tip: tokens.accent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BeamPainter extends CustomPainter {
  _BeamPainter({
    required this.progress,
    required this.radius,
    required this.color,
    required this.tip,
  });

  final double progress;
  final double radius;
  final Color color;
  final Color tip;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(1),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final length = metric.length;
    const beamFraction = 0.22;
    final start = progress * length;
    const segments = 14;
    for (var i = 0; i < segments; i++) {
      final segStart = start + (i / segments) * beamFraction * length;
      final segEnd = start + ((i + 1) / segments) * beamFraction * length;
      final t = i / segments;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color =
            Color.lerp(color, tip, t)!.withValues(alpha: 0.08 + 0.85 * t * t);
      var a = segStart % length;
      final b = segEnd % length;
      if (b < a) {
        canvas.drawPath(metric.extractPath(a, length), paint);
        a = 0;
      }
      canvas.drawPath(metric.extractPath(a, b), paint);
    }
  }

  @override
  bool shouldRepaint(_BeamPainter old) =>
      old.progress != progress || old.color != color || old.tip != tip;
}

/// Shimmer sweep for the primary action: a soft highlight crosses the
/// button every few seconds. Transform only, clipped, bounded.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.radius = 14});

  final Widget child;
  final double radius;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: Stack(
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final t = (_controller.value / 0.35).clamp(0.0, 1.0);
                    if (t >= 1) return const SizedBox.shrink();
                    return FractionallySizedBox(
                      widthFactor: 0.45,
                      alignment: Alignment(-1.6 + 3.2 * t, 0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.28),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Designed QR mark for the black Présence button: rounded scan-frame
/// corners, inner squares, mint MC dot in the centre (preview).
class QrMark extends StatelessWidget {
  const QrMark({super.key, this.size = 21, this.color = Colors.white});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    return CustomPaint(
      size: Size.square(size),
      painter: _QrMarkPainter(color: color, dot: tokens.theme.accentNoir),
    );
  }
}

class _QrMarkPainter extends CustomPainter {
  _QrMarkPainter({required this.color, required this.dot});

  final Color color;
  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.11
      ..strokeCap = StrokeCap.round
      ..color = color;
    final corner = s * 0.30;
    final inset = s * 0.06;
    for (final (dx, dy, sx, sy) in [
      (inset, inset, 1.0, 1.0),
      (s - inset, inset, -1.0, 1.0),
      (inset, s - inset, 1.0, -1.0),
      (s - inset, s - inset, -1.0, -1.0),
    ]) {
      final path = Path()
        ..moveTo(dx + sx * corner, dy)
        ..lineTo(dx + sx * s * 0.10, dy)
        ..quadraticBezierTo(dx, dy, dx, dy + sy * s * 0.10)
        ..lineTo(dx, dy + sy * corner);
      canvas.drawPath(path, stroke);
    }
    final fill = Paint()..color = color;
    final sq = s * 0.16;
    for (final offset in [
      Offset(s * 0.22, s * 0.22),
      Offset(s * 0.62, s * 0.22),
      Offset(s * 0.22, s * 0.62),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          offset & Size.square(sq),
          Radius.circular(sq * 0.35),
        ),
        fill,
      );
    }
    canvas.drawCircle(
      Offset(s * 0.70, s * 0.70),
      s * 0.10,
      Paint()..color = dot,
    );
  }

  @override
  bool shouldRepaint(_QrMarkPainter old) =>
      old.color != color || old.dot != dot;
}

/// Sliding toast (V3): floating pill, mint check, friendly copy.
void showMcToast(BuildContext context, String message, {bool success = true}) {
  final tokens = McTokens.of(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              success ? Icons.check_circle_rounded : Icons.info_rounded,
              color: success ? tokens.theme.accentNoir : tokens.theme.noir,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        duration: const Duration(seconds: 3),
      ),
    );
}

/// Expand/collapse section with height+opacity animation.
class ExpandableSection extends StatefulWidget {
  const ExpandableSection({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.initiallyExpanded = false,
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final bool initiallyExpanded;

  @override
  State<ExpandableSection> createState() => _ExpandableSectionState();
}

class _ExpandableSectionState extends State<ExpandableSection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.line),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, color: tokens.primary, size: 22),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        color: tokens.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: Icon(Icons.keyboard_arrow_down_rounded,
                        color: tokens.muted),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? AnimatedOpacity(
                    opacity: 1,
                    duration: const Duration(milliseconds: 220),
                    child: widget.child,
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }
}
