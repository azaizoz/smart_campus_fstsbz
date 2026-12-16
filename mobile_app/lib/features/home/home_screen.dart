import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/contracts/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../../l10n/app_localizations.dart';
import '../announcements/announcements_provider.dart';
import '../auth/auth_provider.dart';
import '../exams/exams_provider.dart';
import '../ftouri/ftouri_provider.dart';
import '../notifications/notifications_provider.dart';
import '../timetable/timetable_provider.dart';

class _NextSession {
  final TimetableEntry entry;
  final int dayOffset;
  final bool inProgress;
  final int minutesToStart;
  final double progress;

  const _NextSession({
    required this.entry,
    required this.dayOffset,
    required this.inProgress,
    required this.minutesToStart,
    required this.progress,
  });
}

class AccueilScreen extends ConsumerWidget {
  const AccueilScreen({super.key});

  String _dayName(int day, bool isAr) {
    const fr = {
      1: 'Lundi',
      2: 'Mardi',
      3: 'Mercredi',
      4: 'Jeudi',
      5: 'Vendredi',
      6: 'Samedi',
      7: 'Dimanche',
    };
    const ar = {
      1: 'الإثنين',
      2: 'الثلاثاء',
      3: 'الأربعاء',
      4: 'الخميس',
      5: 'الجمعة',
      6: 'السبت',
      7: 'الأحد',
    };
    return (isAr ? ar[day] : fr[day]) ?? '';
  }

  String _todayStr() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  _NextSession? _findNextSession(List<TimetableEntry> entries) {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    for (var offset = 0; offset < 7; offset++) {
      final weekday = ((now.weekday - 1 + offset) % 7) + 1;
      final dayEntries = entries.where((e) => e.dayOfWeek == weekday).toList()
        ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
      for (final e in dayEntries) {
        if (offset == 0 && e.endMinute <= nowMin) {
          continue;
        }
        final inProgress = offset == 0 && nowMin >= e.startMinute;
        final progress = inProgress
            ? ((nowMin - e.startMinute) / (e.endMinute - e.startMinute))
                .clamp(0.0, 1.0)
            : 0.0;
        return _NextSession(
          entry: e,
          dayOffset: offset,
          inProgress: inProgress,
          minutesToStart: offset == 0 ? e.startMinute - nowMin : 0,
          progress: progress,
        );
      }
    }
    return null;
  }

  String _nextLabel(_NextSession n, bool isAr) {
    if (n.inProgress) return isAr ? 'جارية الآن' : 'En cours';
    if (n.dayOffset == 0)
      return isAr
          ? 'بعد ${n.minutesToStart} دقيقة'
          : 'dans ${n.minutesToStart} min';
    if (n.dayOffset == 1) return isAr ? 'غداً' : 'demain';
    return _dayName(((DateTime.now().weekday - 1 + n.dayOffset) % 7) + 1, isAr);
  }

  String _examWhen(String date, bool isAr) {
    try {
      final d = DateTime.parse(date);
      final now = DateTime.now();
      final base = DateTime(now.year, now.month, now.day);
      final diff = d.difference(base).inDays;
      if (diff == 0) return isAr ? 'اليوم' : "Aujourd'hui";
      if (diff == 1) return isAr ? 'غداً' : 'demain';
      return date;
    } catch (_) {
      return date;
    }
  }

  String _groupLabel(StudentProfile p, bool isAr) {
    if (p.groupCode != null && p.groupCode!.isNotEmpty) return p.groupCode!;
    final g = p.groupId;
    if (g != null && g.startsWith('grp-')) return g.substring(4).toUpperCase();
    if (g != null && g.isNotEmpty) return g.toUpperCase();
    return p.role == 'professor'
        ? (isAr ? 'أستاذ' : 'Professeur')
        : (isAr ? 'إداري' : 'Admin');
  }

  Widget _header(BuildContext context, bool isAr, StudentProfile? profile,
      int unreadCount) {
    final name =
        profile == null ? '' : (isAr ? profile.fullNameAr : profile.fullNameFr);
    final firstName =
        name.split(' ').firstWhere((w) => w.isNotEmpty, orElse: () => '');
    return Container(
      padding: EdgeInsets.fromLTRB(
          20, MediaQuery.of(context).padding.top + 16, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.teal,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'مرحباً، $firstName' : 'Bonjour, $firstName',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  isAr ? 'مرحباً بك في الكلية' : 'Bienvenue au campus',
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 22),
                ),
                const SizedBox(height: 12),
                if (profile != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.lime,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _groupLabel(profile, isAr),
                      style: const TextStyle(
                          color: AppColors.ink,
                          fontWeight: FontWeight.bold,
                          fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => context.push('/notifications'),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.notifications_outlined,
                      color: Colors.white),
                ),
                if (unreadCount > 0)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                          color: AppColors.pink, shape: BoxShape.circle),
                      constraints:
                          const BoxConstraints(minWidth: 18, minHeight: 18),
                      child: Text(
                        '$unreadCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _nextCourseCard(BuildContext context, bool isAr, _NextSession? next) {
    if (next == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          isAr
              ? 'لا توجد حصص قادمة هذا الأسبوع'
              : 'Aucune séance à venir cette semaine',
          style: const TextStyle(color: Colors.white),
        ),
      );
    }
    final e = next.entry;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.yellow, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.teal,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isAr ? 'الحصة القادمة' : 'Prochain cours',
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 11),
                ),
              ),
              const Spacer(),
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                    color: AppColors.lime, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                _nextLabel(next, isAr),
                style: const TextStyle(
                    color: AppColors.lime,
                    fontWeight: FontWeight.bold,
                    fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isAr ? e.courseTitleAr : e.courseTitleFr,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.schedule, size: 16, color: Colors.white70),
                  const SizedBox(width: 6),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(e.formattedTimeRange(),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13)),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.meeting_room_outlined,
                      size: 16, color: Colors.white70),
                  const SizedBox(width: 6),
                  Text(e.roomLabel,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.class_outlined,
                      size: 16, color: Colors.white70),
                  const SizedBox(width: 6),
                  Text(e.sessionType,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: next.progress,
              minHeight: 6,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.pink),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickTile(BuildContext context,
      {required IconData icon,
      required Color bg,
      required Color iconColor,
      required String label,
      required VoidCallback onTap}) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: bg, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _missRow(BuildContext context,
      {required IconData icon,
      required Color iconBg,
      required Color iconColor,
      required String title,
      required String subtitle,
      Widget? trailing,
      required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: iconBg, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final role = profile?.role;
    final unreadCount = ref.watch(notificationsProvider).unreadCount;
    final tt = ref.watch(timetableProvider);
    final exams = ref.watch(examsProvider);
    final ftouri = ref.watch(ftouriProvider);
    final anns = ref.watch(announcementsProvider);

    final next = _findNextSession(tt.entries);
    final today = _todayStr();
    final upcomingExams =
        exams.exams.where((e) => e.date.compareTo(today) >= 0).toList()
          ..sort((a, b) {
            final c = a.date.compareTo(b.date);
            return c != 0 ? c : a.startMinute.compareTo(b.startMinute);
          });
    final nextExam = upcomingExams.isEmpty ? null : upcomingExams.first;
    final latestAnn =
        anns.announcements.isEmpty ? null : anns.announcements.first;

    return Scaffold(
      bottomNavigationBar: const AppBottomNav(current: AppTab.accueil),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            ref.read(timetableProvider.notifier).loadTimetable(),
            ref.read(examsProvider.notifier).loadExams(),
            ref.read(ftouriProvider.notifier).loadAll(),
            ref.read(announcementsProvider.notifier).loadAnnouncements(),
          ]);
        },
        child: Builder(
          builder: (context) {
            if (tt.loading && tt.entries.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (tt.error != null && tt.entries.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tt.error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          ref.read(timetableProvider.notifier).loadTimetable(),
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              );
            }
            return ListView(
              padding: EdgeInsets.zero,
              children: [
                _header(context, isAr, profile, unreadCount),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _nextCourseCard(context, isAr, next),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          _quickTile(context,
                              icon: Icons.calendar_month,
                              bg: AppColors.teal,
                              iconColor: Colors.white,
                              label: isAr ? 'الجدول' : 'Emploi du temps',
                              onTap: () => context.go('/timetable')),
                          const SizedBox(width: 10),
                          _quickTile(context,
                              icon: Icons.meeting_room_outlined,
                              bg: AppColors.pink,
                              iconColor: Colors.white,
                              label: isAr ? 'قاعة فارغة' : 'Salles libres',
                              onTap: () => context.push('/rooms/free')),
                          const SizedBox(width: 10),
                          _quickTile(context,
                              icon: Icons.campaign_outlined,
                              bg: AppColors.yellow,
                              iconColor: AppColors.ink,
                              label: isAr ? 'الإعلانات' : 'Annonces',
                              onTap: () => context.push('/announcements')),
                          const SizedBox(width: 10),
                          _quickTile(context,
                              icon: Icons.smart_toy_outlined,
                              bg: AppColors.lime,
                              iconColor: AppColors.ink,
                              label: isAr ? 'المساعد' : 'Assistant IA',
                              onTap: () => context.push('/chatbot')),
                          const SizedBox(width: 10),
                          _quickTile(context,
                              icon: Icons.menu_book_outlined,
                              bg: AppColors.teal,
                              iconColor: Colors.white,
                              label: isAr ? 'المواد' : 'Mes matières',
                              onTap: () => context.push('/matieres')),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(
                        isAr ? 'لا يفوتك' : 'À ne pas manquer',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      const SizedBox(height: 12),
                      if (nextExam != null)
                        _missRow(
                          context,
                          icon: Icons.schedule,
                          iconBg: AppColors.yellow,
                          iconColor: AppColors.ink,
                          title:
                              '${(isAr ? nextExam.courseTitleAr : nextExam.courseTitleFr).isNotEmpty ? (isAr ? nextExam.courseTitleAr : nextExam.courseTitleFr) : nextExam.courseCode} — ${_examWhen(nextExam.date, isAr)}',
                          subtitle:
                              '${nextExam.start} – ${nextExam.end} · ${nextExam.roomLabel}',
                          trailing: exams.remindedIds.contains(nextExam.id)
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                      color: AppColors.lime,
                                      borderRadius: BorderRadius.circular(20)),
                                  child: Text(isAr ? 'تم ✓' : 'Rappel ✓',
                                      style: const TextStyle(
                                          color: AppColors.ink,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                )
                              : InkWell(
                                  onTap: () async {
                                    final err = await ref
                                        .read(examsProvider.notifier)
                                        .createReminder(nextExam);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(err ??
                                              (isAr
                                                  ? 'تمت إضافة التذكير'
                                                  : 'Rappel ajouté'))),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(20),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                        color: AppColors.yellow,
                                        borderRadius:
                                            BorderRadius.circular(20)),
                                    child: Text(isAr ? 'تذكير' : 'Rappel',
                                        style: const TextStyle(
                                            color: AppColors.ink,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12)),
                                  ),
                                ),
                          onTap: () => context.push('/exams'),
                        ),
                      if (role != 'admin')
                        _missRow(
                          context,
                          icon: Icons.restaurant,
                          iconBg: AppColors.lime,
                          iconColor: AppColors.ink,
                          title: 'Ftouri',
                          subtitle: isAr
                              ? '${ftouri.balance} تذاكر متبقية'
                              : '${ftouri.balance} tickets restants',
                          trailing: Icon(
                              isAr ? Icons.chevron_left : Icons.chevron_right,
                              color: AppColors.muted),
                          onTap: () => context.push('/ftouri'),
                        ),
                      if (latestAnn != null)
                        _missRow(
                          context,
                          icon: Icons.campaign_outlined,
                          iconBg: AppColors.teal,
                          iconColor: Colors.white,
                          title: isAr ? latestAnn.titleAr : latestAnn.titleFr,
                          subtitle: isAr ? latestAnn.bodyAr : latestAnn.bodyFr,
                          trailing: Icon(
                              isAr ? Icons.chevron_left : Icons.chevron_right,
                              color: AppColors.muted),
                          onTap: () => context.push('/announcements'),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
