import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Splash Design V3 : le logo MC se dessine au trait en 500 ms
/// (technique threads_logo_animation : un seul AnimationController,
/// PathMetrics calculées une fois et cachées, aucun package, aucune
/// image), point mint qui pulse, nom en fondu, puis révélation de
/// l'app. Respecte « réduire les animations » : logo complet immédiat.
class McSplash extends StatefulWidget {
  const McSplash({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<McSplash> createState() => _McSplashState();
}

class _McSplashState extends State<McSplash> with TickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce) {
      _draw.value = 1;
      Future<void>.delayed(const Duration(milliseconds: 160), _leave);
    } else {
      _draw.forward().whenComplete(_leave);
    }
  }

  Future<void> _leave() async {
    if (!mounted) return;
    await _fade.forward();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _draw.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    final dark = tokens.dark;
    return AnimatedBuilder(
      animation: Listenable.merge([_draw, _fade]),
      builder: (context, _) {
        final t = _draw.value;
        final drawT = (t / 0.76).clamp(0.0, 1.0);
        final nameT = ((t - 0.5) / 0.5).clamp(0.0, 1.0);
        final dotPulse = 1 + 0.35 * math.sin(nameT * math.pi);
        return Opacity(
          opacity: 1 - _fade.value,
          child: ColoredBox(
            color: dark ? AppColors.noir : AppColors.cream,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(150, 150),
                      painter: _McLogoPainter(
                        progress: Curves.easeInOutCubic.transform(drawT),
                        color: dark ? const Color(0xFFFAFAFA) : AppColors.ink,
                        dot: tokens.theme.accentNoir,
                        dotScale: dotPulse,
                        dotOpacity: nameT,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Opacity(
                    opacity: nameT,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - nameT)),
                      child: Column(
                        children: [
                          Text(
                            'Mon Campus',
                            style: TextStyle(
                              color: dark
                                  ? const Color(0xFFFAFAFA)
                                  : AppColors.ink,
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'FST Sidi Bouzid',
                            style: TextStyle(
                              color: tokens.muted,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 2.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _McLogoPainter extends CustomPainter {
  _McLogoPainter({
    required this.progress,
    required this.color,
    required this.dot,
    required this.dotScale,
    required this.dotOpacity,
  });

  final double progress;
  final Color color;
  final Color dot;
  final double dotScale;
  final double dotOpacity;

  static List<ui.PathMetric>? _metricsCache;

  static List<ui.PathMetric> get _metrics {
    final cached = _metricsCache;
    if (cached != null) return cached;
    final m = Path()
      ..moveTo(14, 74)
      ..lineTo(14, 26)
      ..lineTo(33, 52)
      ..lineTo(52, 26)
      ..lineTo(52, 74);
    final c = Path()
      ..addArc(
        Rect.fromCircle(center: const Offset(72, 50), radius: 21),
        -0.88,
        -4.53,
      );
    final metrics = [
      ...m.computeMetrics(),
      ...c.computeMetrics(),
    ];
    _metricsCache = metrics;
    return metrics;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 100;
    canvas.scale(scale);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final metrics = _metrics;
    final spans = [(0.0, 0.58), (0.42, 1.0)];
    for (var i = 0; i < metrics.length && i < spans.length; i++) {
      final (from, to) = spans[i];
      final local = ((progress - from) / (to - from)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final metric = metrics[i];
      canvas.drawPath(
        metric.extractPath(0, metric.length * local),
        paint,
      );
    }
    if (dotOpacity > 0) {
      canvas.drawCircle(
        const Offset(91, 71),
        5.2 * dotScale,
        Paint()..color = dot.withValues(alpha: dotOpacity),
      );
    }
  }

  @override
  bool shouldRepaint(_McLogoPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.dotScale != dotScale ||
      old.dotOpacity != dotOpacity;
}
