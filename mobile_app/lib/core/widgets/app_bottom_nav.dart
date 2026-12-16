import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../../features/auth/auth_provider.dart';

enum AppTab { accueil, timetable, grades, more }

/// Barre de navigation du bas — style de la maquette « Plus » validée
/// (2026-12-16) : barre blanche attachée, bouton QR rose central avec
/// bordure et ombre décalée, onglet Plus en grille.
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final role = ref.watch(authProvider).profile?.role;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = isDark ? AppColors.ink : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final activeColor = isDark ? AppColors.lime : AppColors.teal;
    final inactiveColor = isDark ? Colors.white70 : AppColors.muted;
    return Container(
      decoration: BoxDecoration(
        color: barColor,
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
              GestureDetector(
                onTap: () => _onQr(context, role, isAr),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.pink,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark ? AppColors.cream : AppColors.ink,
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark ? AppColors.cream : AppColors.ink,
                        offset: const Offset(3, 3),
                        blurRadius: 0,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.qr_code_2,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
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
    );
  }
}
