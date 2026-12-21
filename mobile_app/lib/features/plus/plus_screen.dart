import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/outbox.dart';
import '../../core/theme/app_theme.dart';
import '../../core/platform.dart';
import '../widgets/home_widgets.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../auth/auth_provider.dart';
import '../ftouri/ftouri_provider.dart';
import '../notifications/notifications_provider.dart';

/// Écran « Plus » — design exact de la maquette validée par l'utilisateur
/// (2026-12-16) : carte profil, menu en carte blanche avec tuiles pastel,
/// badges notifications/Ftouri, bouton déconnexion.
class PlusScreen extends ConsumerStatefulWidget {
  const PlusScreen({super.key});

  @override
  ConsumerState<PlusScreen> createState() => _PlusScreenState();
}

class _PlusScreenState extends ConsumerState<PlusScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Badges à jour à l'ouverture de l'écran.
      ref.read(ftouriProvider.notifier).loadAll();
      ref.read(notificationsProvider.notifier).refresh();
    });
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'MC';
    if (parts.length == 1) {
      final word = parts.first;
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  Future<void> _confirmLogout(bool isAr) async {
    // Logout wipes the offline cache on this phone: confirm first
    // (même dialogue que l'écran profil).
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'تسجيل الخروج' : 'Se déconnecter'),
        content: Text(isAr
            ? 'سيتم حذف البيانات المخزنة على هذا الهاتف (الجدول، النتائج، الإعلانات).'
            : 'Les données enregistrées sur ce téléphone (emploi, notes, annonces) seront supprimées.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'خروج' : 'Déconnexion'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      ref.read(authProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final unreadCount = ref.watch(notificationsProvider).unreadCount;
    final balance = ref.watch(ftouriProvider).balance;
    final pendingCount = ref.watch(outboxProvider).length;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final role = profile?.role;
    final name = profile == null
        ? 'Mon Campus'
        : (isAr ? profile.fullNameAr : profile.fullNameFr);
    final roleLabel = switch (role) {
      'professor' => isAr ? 'أستاذ' : 'Professeur',
      'admin' => isAr ? 'إداري' : 'Administrateur',
      'club_admin' => isAr ? 'مسؤول نادي' : 'Responsable de club',
      _ => isAr ? 'طالب' : 'Étudiant',
    };
    final groupLabel = profile?.groupCode?.replaceAll('-', ' · ');
    final subtitle = '${groupLabel ?? roleLabel} — FST Sidi Bouzid';
    final isActive = profile?.isActive ?? true;
    BoxDecoration cardDecoration() => BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor),
          boxShadow: isDark
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
        );

    Widget menuRow({
      required IconData icon,
      required Color tileColor,
      required String label,
      required VoidCallback onTap,
      Widget? badge,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tileColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppColors.ink, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (badge != null) ...[
                badge,
                const SizedBox(width: 6),
              ],
              Icon(Icons.chevron_right, color: AppColors.muted, size: 22),
            ],
          ),
        ),
      );
    }

    const tileBlue = Color(0xFFD9EAF5);
    const tileYellow = Color(0xFFFFEFC2);
    const tileLime = Color(0xFFE7F6C9);
    const tilePink = Color(0xFFF9DCEB);

    return Scaffold(
      bottomNavigationBar: const AppBottomNav(current: AppTab.more),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text(
              isAr ? 'المزيد' : 'Plus',
              style: TextStyle(
                color: textColor,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: cardDecoration(),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppColors.yellow,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.ink, width: 2),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.pink,
                          offset: Offset(4, 4),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _initials(name),
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: isActive
                          ? const Color(0xFFD6EAF3)
                          : const Color(0xFFF9DCEB),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isActive
                          ? (isAr ? 'نشط' : 'Actif')
                          : (isAr ? 'معطل' : 'Inactif'),
                      style: TextStyle(
                        color: isActive ? AppColors.teal : AppColors.pink,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: cardDecoration(),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Column(
                children: [
                  menuRow(
                    icon: Icons.notifications_outlined,
                    tileColor: tileBlue,
                    label: isAr ? 'الإشعارات' : 'Notifications',
                    onTap: () => context.push('/notifications'),
                    badge: unreadCount > 0
                        ? CircleAvatar(
                            radius: 11,
                            backgroundColor: AppColors.pink,
                            child: Text(
                              '$unreadCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        : null,
                  ),
                  if (role == 'student' || role == 'professor')
                    menuRow(
                      icon: Icons.alarm_outlined,
                      tileColor: tileYellow,
                      label:
                          isAr ? 'الامتحانات والتذكيرات' : 'Examens et rappels',
                      onTap: () => context.push('/exams'),
                    ),
                  if (role == 'student')
                    menuRow(
                      icon: Icons.fact_check_outlined,
                      tileColor: tilePink,
                      label: isAr ? 'حضوري' : 'Ma présence',
                      onTap: () => context.push('/presence'),
                    ),
                  menuRow(
                    icon: Icons.restaurant_outlined,
                    tileColor: tileLime,
                    label: isAr ? 'فطوري' : 'Ftouri',
                    onTap: () => context.push('/ftouri'),
                    badge: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.lime,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isAr ? '$balance تذاكر' : '$balance tickets',
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (role == 'student' || role == 'professor')
                    menuRow(
                      icon: Icons.people_outline,
                      tileColor: tilePink,
                      label: isAr ? 'النوادي' : 'Clubs',
                      onTap: () => context.push('/clubs'),
                    ),
                  if (role == 'student' || role == 'professor')
                    menuRow(
                      icon: Icons.timer_outlined,
                      tileColor: tileLime,
                      label: 'Focus / تركيز',
                      onTap: () => context.push('/pomodoro'),
                    ),
                  if (!isLinuxDesktop)
                    menuRow(
                    icon: Icons.widgets_outlined,
                    tileColor: tileYellow,
                    label: isAr
                        ? 'زيد widget للشاشة الرئيسية'
                        : "Ajouter un widget à l'écran d'accueil",
                    onTap: () async {
                      final ok = await HomeWidgets.requestPin(
                          HomeWidgets.nextCourseProvider);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(isAr
                                ? 'اضغط مطولاً على الشاشة الرئيسية واختار Widgets ثم Mon Campus'
                                : "Appui long sur l'écran d'accueil, puis Widgets, puis Mon Campus"),
                          ),
                        );
                      }
                    },
                  ),
                  if (role == 'professor')
                    menuRow(
                      icon: Icons.picture_as_pdf_outlined,
                      tileColor: tileYellow,
                      label: isAr ? 'دروسي (PDF)' : 'Mes cours (PDF)',
                      onTap: () => context.push('/mes-cours'),
                    ),
                  menuRow(
                    icon: Icons.smart_toy_outlined,
                    tileColor: tileBlue,
                    label: isAr ? 'المساعد الذكي' : 'Assistant IA',
                    onTap: () => context.push('/chatbot'),
                  ),
                  if (role == 'student')
                    menuRow(
                      icon: Icons.chat_bubble_outline,
                      tileColor: tileYellow,
                      label: isAr ? 'الدعم' : 'Support',
                      onTap: () => context.push('/support'),
                    ),
                  if (pendingCount > 0)
                    menuRow(
                      icon: Icons.pending_actions_outlined,
                      tileColor: tileBlue,
                      label: isAr ? 'الإجراءات المعلقة' : 'Actions en attente',
                      onTap: () => context.push('/outbox'),
                      badge: CircleAvatar(
                        radius: 11,
                        backgroundColor: AppColors.pink,
                        child: Text(
                          '$pendingCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  menuRow(
                    icon: Icons.person_outline,
                    tileColor: tilePink,
                    label: isAr ? 'ملفي الشخصي' : 'Mon profil',
                    onTap: () => context.push('/profile'),
                  ),
                  menuRow(
                    icon: Icons.calculate_outlined,
                    tileColor: tileLime,
                    label: isAr ? 'Calculatrice علمية' : 'Calculatrice',
                    onTap: () => context.push('/calculator'),
                  ),
                  menuRow(
                    icon: Icons.tune,
                    tileColor: tileLime,
                    label: isAr ? 'الإعدادات' : 'Paramètres',
                    onTap: () => context.push('/settings'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () => _confirmLogout(isAr),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 58,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF14506E)
                      : const Color(0xFFD6EAF3),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark ? AppColors.cream : AppColors.ink,
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark ? AppColors.cream : AppColors.ink,
                      offset: const Offset(0, 4),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.logout,
                      color: isDark ? AppColors.tealLight : AppColors.teal,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      isAr ? 'تسجيل الخروج' : 'Se déconnecter',
                      style: TextStyle(
                        color: isDark ? AppColors.tealLight : AppColors.teal,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
