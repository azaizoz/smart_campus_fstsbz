import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/outbox.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/v3_widgets.dart';
import '../auth/auth_provider.dart';
import '../ftouri/ftouri_provider.dart';
import '../notifications/notifications_provider.dart';
import '../widgets/home_widgets.dart';

/// Menu compte Design V3 — même contenu dans la feuille avatar de
/// l'Accueil et dans l'onglet Plus : notifications, examens/rappels,
/// ma présence, Ftouri, annonces, assistant IA, support, profil,
/// paramètres/thèmes, widget écran d'accueil, actions en attente,
/// déconnexion. Aucun bouton mort.
Future<void> showAccountSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const AccountMenu(),
  );
}

class AccountMenu extends ConsumerStatefulWidget {
  const AccountMenu({super.key, this.embedded = false});

  /// True dans la page Plus (pas de feuille à fermer avant navigation).
  final bool embedded;

  @override
  ConsumerState<AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends ConsumerState<AccountMenu> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
    if (confirm == true && mounted) {
      if (!widget.embedded) Navigator.of(context).pop();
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
    final tokens = McTokens.of(context);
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

    void go(String route) {
      if (!widget.embedded) Navigator.of(context).pop();
      context.push(route);
    }

    Widget row({
      required IconData filled,
      required IconData outlined,
      required String label,
      required VoidCallback onTap,
      Widget? badge,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              GlassIconTile(
                filled: filled,
                outlined: outlined,
                size: 46,
                iconSize: 23,
                radius: 15,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: tokens.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (badge != null) ...[
                badge,
                const SizedBox(width: 6),
              ],
              Icon(Icons.chevron_right_rounded, color: tokens.muted, size: 22),
            ],
          ),
        ),
      );
    }

    Widget countBadge(int count) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: tokens.primary,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: widget.embedded
              ? double.infinity
              : MediaQuery.of(context).size.height * 0.88,
        ),
        child: ListView(
          shrinkWrap: !widget.embedded,
          padding: EdgeInsets.fromLTRB(20, 4, 20, widget.embedded ? 150 : 20),
          children: [
            Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _initials(name),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: tokens.text,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(color: tokens.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color:
                        isActive ? tokens.theme.accentTint : tokens.theme.tint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    isActive
                        ? (isAr ? 'نشط' : 'Actif')
                        : (isAr ? 'معطل' : 'Inactif'),
                    style: TextStyle(
                      color: isActive
                          ? tokens.theme.accentDeep
                          : tokens.theme.deep,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            row(
              filled: Icons.notifications_rounded,
              outlined: Icons.notifications_outlined,
              label: isAr ? 'الإشعارات' : 'Notifications',
              onTap: () => go('/notifications'),
              badge: unreadCount > 0 ? countBadge(unreadCount) : null,
            ),
            if (role == 'student' || role == 'professor')
              row(
                filled: Icons.alarm_rounded,
                outlined: Icons.alarm_outlined,
                label: isAr ? 'الامتحانات والتذكيرات' : 'Examens et rappels',
                onTap: () => go('/exams'),
              ),
            if (role == 'student')
              row(
                filled: Icons.fact_check_rounded,
                outlined: Icons.fact_check_outlined,
                label: isAr ? 'حضوري' : 'Ma présence',
                onTap: () => go('/presence'),
              ),
            row(
              filled: Icons.restaurant_rounded,
              outlined: Icons.restaurant_outlined,
              label: isAr ? 'فطوري' : 'Ftouri',
              onTap: () => go('/ftouri'),
              badge: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.theme.accentTint,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isAr ? '$balance تذاكر' : '$balance tickets',
                  style: TextStyle(
                    color: tokens.theme.accentDeep,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            row(
              filled: Icons.campaign_rounded,
              outlined: Icons.campaign_outlined,
              label: isAr ? 'الإعلانات' : 'Annonces',
              onTap: () => go('/announcements'),
            ),
            row(
              filled: Icons.smart_toy_rounded,
              outlined: Icons.smart_toy_outlined,
              label: isAr ? 'المساعد الذكي' : 'Assistant IA',
              onTap: () => go('/chatbot'),
            ),
            if (role == 'student')
              row(
                filled: Icons.chat_bubble_rounded,
                outlined: Icons.chat_bubble_outline,
                label: isAr ? 'الدعم' : 'Support',
                onTap: () => go('/support'),
              ),
            row(
              filled: Icons.widgets_rounded,
              outlined: Icons.widgets_outlined,
              label: isAr
                  ? 'زيد widget للشاشة الرئيسية'
                  : "Ajouter un widget à l'écran d'accueil",
              onTap: () async {
                final ok = await HomeWidgets.requestPin(
                    HomeWidgets.nextCourseProvider);
                if (!ok && context.mounted) {
                  showMcToast(
                    context,
                    isAr
                        ? 'اضغط مطولاً على الشاشة الرئيسية واختار Widgets ثم Mon Campus'
                        : "Appui long sur l'écran d'accueil, puis Widgets, puis Mon Campus",
                    success: false,
                  );
                }
              },
            ),
            if (pendingCount > 0)
              row(
                filled: Icons.pending_actions_rounded,
                outlined: Icons.pending_actions_outlined,
                label: isAr ? 'الإجراءات المعلقة' : 'Actions en attente',
                onTap: () => go('/outbox'),
                badge: countBadge(pendingCount),
              ),
            row(
              filled: Icons.person_rounded,
              outlined: Icons.person_outline,
              label: isAr ? 'ملفي الشخصي' : 'Mon profil',
              onTap: () => go('/profile'),
            ),
            row(
              filled: Icons.tune_rounded,
              outlined: Icons.tune_outlined,
              label: isAr ? 'الإعدادات والثيمات' : 'Paramètres et thèmes',
              onTap: () => go('/settings'),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => _confirmLogout(isAr),
              icon: const Icon(Icons.logout_rounded, size: 20),
              label: Text(isAr ? 'تسجيل الخروج' : 'Se déconnecter'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: BorderSide(
                  color: AppColors.error.withValues(alpha: 0.45),
                ),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle: const TextStyle(
                    fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
