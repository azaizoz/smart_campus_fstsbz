import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import 'app_animations.dart';
import '../../features/auth/auth_provider.dart';

enum AppTab { accueil, timetable, grades, more }

/// Barre de navigation du bas — maquette validée par l'utilisateur
/// (2026-12-16) : barre aux coins supérieurs arrondis avec bordure,
/// bouton central rose relevé (grille) qui dépasse au-dessus de la barre.
///
/// V3 light animation (plan 19): the active bubble slides and morphs
/// between icons with a 400ms spring curve, the icon scales up and
/// the label crossfades. The bar keeps its current shape (not the
/// V3 glass pill) — only the motion is new. It is built once by the
/// persistent shell (app_shell.dart); only the bubble morphs on tab
/// switches. Reduced motion = instant.
class AppBottomNav extends ConsumerStatefulWidget {
  const AppBottomNav({super.key, required this.current, this.onTab});

  final AppTab current;

  /// Tab switch handler from the persistent shell. When null (bar
  /// used standalone) taps fall back to plain route navigation.
  final ValueChanged<int>? onTab;

  @override
  ConsumerState<AppBottomNav> createState() => _AppBottomNavState();
}

class _AppBottomNavState extends ConsumerState<AppBottomNav> {
  static int? _lastSlot;
  late int _displaySlot;

  int get _slot => widget.current.index;

  @override
  void initState() {
    super.initState();
    _displaySlot = _lastSlot ?? _slot;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_displaySlot != _slot) setState(() => _displaySlot = _slot);
      _lastSlot = _slot;
    });
  }

  @override
  void didUpdateWidget(AppBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_displaySlot != _slot) {
      setState(() => _displaySlot = _slot);
      _lastSlot = _slot;
    }
  }

  void _onQr(BuildContext context, String? role, bool isAr) {
    if (role == 'student') {
      context.push('/attendance/scan');
    } else {
      showAppToast(
        context,
        isAr
            ? 'اضغط على زر بدء الحضور QR في بطاقة الحصة'
            : 'Utilise le bouton QR de la séance',
      );
    }
  }

  Widget _item(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required Color inactiveColor,
    required VoidCallback onTap,
  }) {
    final color = active ? activeColor : inactiveColor;
    final reduced = reducedMotion(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: active ? 1.15 : 1,
                duration: Duration(milliseconds: reduced ? 1 : 320),
                curve: Curves.easeOutBack,
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(height: 4),
              AnimatedDefaultTextStyle(
                duration: Duration(milliseconds: reduced ? 1 : 280),
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                ),
                child: Text(label),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Desktop width: the sidebar (app.dart) replaces the bottom bar.
    if (MediaQuery.sizeOf(context).width >= 820) {
      return const SizedBox.shrink();
    }
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final role = ref.watch(authProvider).profile?.role;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = isDark ? const Color(0xFF1D1A24) : Colors.white;
    final borderColor = isDark ? const Color(0xFF3A3542) : AppColors.ink;
    final activeColor = isDark ? AppColors.lime : AppColors.teal;
    final inactiveColor = isDark ? Colors.white70 : AppColors.muted;
    final reduced = reducedMotion(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 20),
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // 4 items + 76px centre gap, inside 8px side padding.
                  final itemWidth = (constraints.maxWidth - 76) / 4;
                  double slotX(int slot) {
                    final x = slot < 2
                        ? slot * itemWidth
                        : 2 * itemWidth + 76 + (slot - 2) * itemWidth;
                    return rtl ? constraints.maxWidth - x - itemWidth : x;
                  }

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedPositioned(
                        duration: Duration(milliseconds: reduced ? 1 : 400),
                        curve: const Cubic(0.34, 1.3, 0.64, 1),
                        left: slotX(_displaySlot) + 4,
                        top: 0,
                        width: itemWidth - 8,
                        height: 52,
                        child: RepaintBoundary(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: activeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          _item(
                            context,
                            icon: Icons.home_outlined,
                            label: isAr ? 'الرئيسية' : 'Accueil',
                            active: widget.current == AppTab.accueil,
                            activeColor: activeColor,
                            inactiveColor: inactiveColor,
                            onTap: () {
                              if (widget.onTab != null) {
                                widget.onTab!(0);
                              } else {
                                context.go('/accueil');
                              }
                            },
                          ),
                          _item(
                            context,
                            icon: Icons.calendar_month_outlined,
                            label: isAr ? 'الجدول' : 'Emploi',
                            active: widget.current == AppTab.timetable,
                            activeColor: activeColor,
                            inactiveColor: inactiveColor,
                            onTap: () {
                              if (widget.onTab != null) {
                                widget.onTab!(1);
                              } else {
                                context.go('/timetable');
                              }
                            },
                          ),
                          const SizedBox(width: 76),
                          _item(
                            context,
                            icon: Icons.bar_chart,
                            label: isAr ? 'النتائج' : 'Notes',
                            active: widget.current == AppTab.grades,
                            activeColor: activeColor,
                            inactiveColor: inactiveColor,
                            onTap: () {
                              if (widget.onTab != null) {
                                widget.onTab!(2);
                              } else {
                                context.go('/matieres');
                              }
                            },
                          ),
                          _item(
                            context,
                            icon: Icons.grid_view_rounded,
                            label: isAr ? 'المزيد' : 'Plus',
                            active: widget.current == AppTab.more,
                            activeColor: activeColor,
                            inactiveColor: inactiveColor,
                            onTap: () {
                              if (widget.onTab != null) {
                                widget.onTab!(3);
                              } else {
                                context.go('/plus');
                              }
                            },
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
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Center(
            child: GestureDetector(
              onTap: () => _onQr(context, role, isAr),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.pink,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? AppColors.ink : AppColors.ink,
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark ? Colors.black54 : AppColors.ink,
                      offset: const Offset(0, 4),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.grid_view_rounded,
                  color: AppColors.ink,
                  size: 30,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
