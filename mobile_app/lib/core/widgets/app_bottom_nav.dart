import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../../features/auth/auth_provider.dart';
import '../../features/notifications/notifications_provider.dart';
import '../../core/services/outbox.dart';

enum AppTab { accueil, timetable, grades, more }

class AppBottomNav extends ConsumerWidget {
  const AppBottomNav({super.key, required this.current});

  final AppTab current;

  void _showMoreSheet(
      BuildContext context, bool isAr, String? role, int unreadCount,
      int pendingCount) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.campaign_outlined),
              title: Text(isAr ? 'الإعلانات' : 'Annonces'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/announcements');
              },
            ),
            if (role == 'student' || role == 'professor')
              ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: Text(isAr ? 'النوادي' : 'Clubs'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push('/clubs');
                },
              ),
            if (role == 'student' || role == 'professor')
              ListTile(
                leading: const Icon(Icons.event_note_outlined),
                title: Text(isAr ? 'الامتحانات' : 'Examens'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push('/exams');
                },
              ),
            ListTile(
              leading: const Icon(Icons.restaurant),
              title: const Text('Ftouri'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/ftouri');
              },
            ),
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(isAr ? 'الإشعارات' : 'Notifications'),
              trailing: unreadCount > 0
                  ? CircleAvatar(
                      radius: 10,
                      backgroundColor: AppColors.pink,
                      child: Text(
                        '$unreadCount',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    )
                  : null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/notifications');
              },
            ),
            ListTile(
              leading: const Icon(Icons.meeting_room_outlined),
              title: Text(isAr ? 'قاعة فارغة' : 'Salle libre'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/rooms/free');
              },
            ),
            if (role == 'student')
              ListTile(
                leading: const Icon(Icons.checklist),
                title: Text(isAr ? 'التذكيرات' : 'Rappels'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push('/reminders');
                },
              ),
            if (role == 'student')
              ListTile(
                leading: const Icon(Icons.support_agent),
                title: Text(isAr ? 'الدعم' : 'Support'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push('/support');
                },
              ),
            ListTile(
              leading: const Icon(Icons.pending_actions_outlined),
              title: Text(isAr ? 'الإجراءات المعلقة' : 'Actions en attente'),
              trailing: pendingCount > 0
                  ? CircleAvatar(
                      radius: 10,
                      backgroundColor: AppColors.pink,
                      child: Text(
                        '$pendingCount',
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    )
                  : null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/outbox');
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(isAr ? 'الملف الشخصي' : 'Profil'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.go('/profile');
              },
            ),
          ],
        ),
      ),
    );
  }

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

  Widget _item(BuildContext context,
      {required IconData icon,
      required String label,
      required bool active,
      required Color activeColor,
      required Color inactiveColor,
      required VoidCallback onTap}) {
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
                  fontWeight: active ? FontWeight.bold : FontWeight.normal),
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
    final unreadCount = ref.watch(notificationsProvider).unreadCount;
    final pendingCount = ref.watch(outboxProvider).length;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = isDark ? AppColors.ink : Colors.white;
    final activeColor = isDark ? AppColors.lime : AppColors.teal;
    final inactiveColor = isDark ? Colors.white70 : AppColors.muted;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        decoration: BoxDecoration(
          color: barColor,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
                color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6)),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _item(context,
                icon: Icons.home_outlined,
                label: isAr ? 'الرئيسية' : 'Accueil',
                active: current == AppTab.accueil,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                onTap: () => context.go('/accueil')),
            _item(context,
                icon: Icons.calendar_month,
                label: isAr ? 'الجدول' : 'Emploi',
                active: current == AppTab.timetable,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                onTap: () => context.go('/timetable')),
            GestureDetector(
              onTap: () => _onQr(context, role, isAr),
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.pink,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.qr_code_scanner,
                    color: Colors.white, size: 28),
              ),
            ),
            _item(context,
                icon: Icons.school_outlined,
                label: isAr ? 'النتائج' : 'Notes',
                active: current == AppTab.grades,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                onTap: () => context.push('/matieres')),
            _item(context,
                icon: Icons.more_horiz,
                label: isAr ? 'المزيد' : 'Plus',
                active: current == AppTab.more,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                onTap: () =>
                    _showMoreSheet(context, isAr, role, unreadCount, pendingCount)),
          ],
        ),
      ),
    );
  }
}
