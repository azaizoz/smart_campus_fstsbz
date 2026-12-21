import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../../features/auth/auth_provider.dart';

enum AppTab { accueil, timetable, grades, more }

/// Barre de navigation du bas — maquette validée par l'utilisateur
/// (2026-12-16) : barre aux coins supérieurs arrondis avec bordure,
/// bouton central rose relevé (grille) qui dépasse au-dessus de la barre.
class AppBottomNav extends ConsumerWidget {
  const AppBottomNav({super.key, required this.current});

  final AppTab current;

  void _onQr(BuildContext context, String? role, bool isAr) {
    if (role == 'student') {
      context.push('/attendance/scan');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr
              ? 'اضغط على زر بدء الحضور QR في بطاقة الحصة'
              : 'Utilise le bouton QR de la séance'),
        ),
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
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 20),
          decoration: BoxDecoration(
            color: barColor,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
              child: Row(
                children: [
                  _item(
                    context,
                    icon: Icons.home_outlined,
                    label: isAr ? 'الرئيسية' : 'Accueil',
                    active: current == AppTab.accueil,
                    activeColor: activeColor,
                    inactiveColor: inactiveColor,
                    onTap: () => context.go('/accueil'),
                  ),
                  _item(
                    context,
                    icon: Icons.calendar_month_outlined,
                    label: isAr ? 'الجدول' : 'Emploi',
                    active: current == AppTab.timetable,
                    activeColor: activeColor,
                    inactiveColor: inactiveColor,
                    onTap: () => context.go('/timetable'),
                  ),
                  const SizedBox(width: 76),
                  _item(
                    context,
                    icon: Icons.bar_chart,
                    label: isAr ? 'النتائج' : 'Notes',
                    active: current == AppTab.grades,
                    activeColor: activeColor,
                    inactiveColor: inactiveColor,
                    onTap: () => context.push('/matieres'),
                  ),
                  _item(
                    context,
                    icon: Icons.grid_view_rounded,
                    label: isAr ? 'المزيد' : 'Plus',
                    active: current == AppTab.more,
                    activeColor: activeColor,
                    inactiveColor: inactiveColor,
                    onTap: () => context.go('/plus'),
                  ),
                ],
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
