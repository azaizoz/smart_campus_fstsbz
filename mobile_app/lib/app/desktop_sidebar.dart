import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/auth_provider.dart';
import '../features/notifications/notifications_provider.dart';

/// Desktop sidebar (window >= 820px wide), same old design language:
/// cream/ink in light, dark surface in dark, teal active in light,
/// lime active in dark. Role navigation mirrors the mobile shells:
/// student, professor and club_admin each keep their own space.
/// The mobile centre QR button does not exist here: students get a
/// « Présence (code) » entry (manual code), professors keep the QR
/// button on their class cards (full-screen QR).
class DesktopSidebar extends ConsumerWidget {
  const DesktopSidebar({
    super.key,
    required this.currentPath,
    required this.router,
  });

  final String currentPath;

  /// The sidebar lives in MaterialApp.builder, outside the
  /// Navigator, so context.go cannot find the GoRouter: navigate
  /// through the router instance directly.
  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final role = profile?.role ?? 'student';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final unread =
        ref.watch(notificationsProvider.select((s) => s.unreadCount));

    final barColor = isDark ? const Color(0xFF1D1A24) : Colors.white;
    final borderColor = isDark ? const Color(0xFF3A3542) : AppColors.ink;
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final activeColor = isDark ? AppColors.lime : AppColors.teal;

    // (icon, fr, ar, route, badge)
    final items = switch (role) {
      'professor' => <(IconData, String, String, String, int)>[
          (Icons.home_outlined, 'Accueil', 'الرئيسية', '/accueil', 0),
          (Icons.calendar_month_outlined, 'Emploi', 'الجدول', '/timetable', 0),
          (Icons.menu_book_outlined, 'Mes cours', 'دروسي', '/mes-cours', 0),
          (Icons.groups_outlined, 'Classes', 'الأقسام', '/classes', 0),
          (Icons.bar_chart, 'Notes', 'النتائج', '/professeur/notes', 0),
          (Icons.people_outline, 'Clubs', 'النوادي', '/clubs', 0),
          (Icons.timer_outlined, 'Focus', 'تركيز', '/pomodoro', 0),
          (
            Icons.notifications_outlined,
            'Notifications',
            'الإشعارات',
            '/notifications',
            unread
          ),
          (Icons.grid_view_rounded, 'Plus', 'المزيد', '/plus', 0),
        ],
      'club_admin' => <(IconData, String, String, String, int)>[
          (Icons.people_outline, 'Clubs', 'النوادي', '/clubs', 0),
          (
            Icons.smart_toy_outlined,
            'Assistant IA',
            'المساعد الذكي',
            '/chatbot',
            0
          ),
          (Icons.grid_view_rounded, 'Plus', 'المزيد', '/club-plus', 0),
          (Icons.settings_outlined, 'Réglages', 'الإعدادات', '/settings', 0),
        ],
      _ => <(IconData, String, String, String, int)>[
          (Icons.home_outlined, 'Accueil', 'الرئيسية', '/accueil', 0),
          (Icons.calendar_month_outlined, 'Emploi', 'الجدول', '/timetable', 0),
          (Icons.bar_chart, 'Notes', 'النتائج', '/matieres', 0),
          (Icons.people_outline, 'Clubs', 'النوادي', '/clubs', 0),
          (Icons.timer_outlined, 'Focus', 'تركيز', '/pomodoro', 0),
          (
            Icons.notifications_outlined,
            'Notifications',
            'الإشعارات',
            '/notifications',
            unread
          ),
          (
            Icons.smart_toy_outlined,
            'Assistant IA',
            'المساعد الذكي',
            '/chatbot',
            0
          ),
          (
            Icons.calculate_outlined,
            'Calculatrice',
            'الحاسبة',
            '/calculator',
            0
          ),
          (
            Icons.qr_code_2_outlined,
            'Présence (code)',
            'الحضور (كود)',
            '/attendance/scan',
            0
          ),
          (Icons.grid_view_rounded, 'Plus', 'المزيد', '/plus', 0),
        ],
    };

    bool isActive(String route) =>
        currentPath == route || currentPath.startsWith('$route/');

    return Container(
      width: 240,
      decoration: BoxDecoration(
        color: barColor,
        border: BorderDirectional(
          end: BorderSide(color: borderColor, width: 1.5),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
              child: Row(
                children: [
                  Image.asset('assets/logo-mark.png', width: 38, height: 38),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Mon Campus',
                      style: TextStyle(
                        color: textColor,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  for (final (icon, fr, ar, route, badge) in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Material(
                        color: isActive(route)
                            ? activeColor.withValues(
                                alpha: isDark ? 0.18 : 0.12)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => router.go(route),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 11),
                            child: Row(
                              children: [
                                Icon(
                                  icon,
                                  size: 22,
                                  color: isActive(route)
                                      ? activeColor
                                      : AppColors.muted,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    isAr ? ar : fr,
                                    style: TextStyle(
                                      color: isActive(route)
                                          ? textColor
                                          : AppColors.muted,
                                      fontSize: 15,
                                      fontWeight: isActive(route)
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                                if (badge > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.pink,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      badge > 99 ? '99+' : '$badge',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(color: borderColor.withValues(alpha: 0.35), height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr
                              ? (profile?.fullNameAr.isNotEmpty == true
                                  ? profile!.fullNameAr
                                  : profile?.fullNameFr ?? '')
                              : profile?.fullNameFr ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          switch (role) {
                            'professor' => isAr ? 'أستاذ' : 'Professeur',
                            'club_admin' => isAr ? 'مسؤول نادي' : 'Admin club',
                            _ => profile?.groupCode ??
                                (isAr ? 'طالب' : 'Étudiant'),
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 36, minHeight: 36),
                    tooltip: isAr ? 'الإعدادات' : 'Réglages',
                    icon: Icon(Icons.settings_outlined, color: textColor),
                    onPressed: () => router.go('/settings'),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 36, minHeight: 36),
                    tooltip: isAr ? 'خروج' : 'Déconnexion',
                    icon: Icon(Icons.logout, color: textColor),
                    onPressed: () => ref.read(authProvider.notifier).signOut(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
