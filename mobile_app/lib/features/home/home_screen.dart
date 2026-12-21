import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/contracts/models.dart';
import '../../core/responsive.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_animations.dart';
import '../../l10n/app_localizations.dart';
import '../announcements/announcements_provider.dart';
import '../chatbot/chatbot_provider.dart';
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

/// Écran Accueil — design exact des maquettes validées par l'utilisateur
/// (2026-12-16), modes clair et sombre : en-tête teal, carte prochain
/// cours avec ombre jaune décalée, tuiles rapides (sans Annonces),
/// section « À ne pas manquer ».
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
        final minutesToStart = offset == 0 ? e.startMinute - nowMin : 0;
        final double progress;
        if (inProgress) {
          progress = ((nowMin - e.startMinute) / (e.endMinute - e.startMinute))
              .clamp(0.0, 1.0);
        } else if (offset == 0) {
          // La barre se remplit à l'approche du début (dernière heure).
          progress = ((60 - minutesToStart) / 60).clamp(0.05, 1.0);
        } else {
          progress = 0.05;
        }
        return _NextSession(
          entry: e,
          dayOffset: offset,
          inProgress: inProgress,
          minutesToStart: minutesToStart,
          progress: progress,
        );
      }
    }
    return null;
  }

  String _nextLabel(_NextSession n, bool isAr) {
    if (n.inProgress) return isAr ? 'جارية الآن' : 'En cours';
    if (n.dayOffset == 0) {
      return isAr
          ? 'بعد ${n.minutesToStart} دقيقة'
          : 'dans ${n.minutesToStart} min';
    }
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
    if (p.groupCode != null && p.groupCode!.isNotEmpty) {
      return p.groupCode!.replaceAll('-', ' · ');
    }
    final g = p.groupId;
    if (g != null && g.startsWith('grp-')) return g.substring(4).toUpperCase();
    if (g != null && g.isNotEmpty) return g.toUpperCase();
    return p.role == 'professor'
        ? (isAr ? 'أستاذ' : 'Professeur')
        : (isAr ? 'إداري' : 'Admin');
  }

  String _sessionTypeLabel(String type, bool isAr) {
    return switch (type) {
      'CM' => isAr ? 'درس' : 'Cours',
      _ => type,
    };
  }

  // Palette des tuiles : pastel en clair, couleurs pleines en sombre.
  ({Color bg, Color icon}) _tileColors(BuildContext context, String kind) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (kind) {
      'blue' => isDark
          ? (bg: AppColors.teal, icon: Colors.white)
          : (bg: const Color(0xFFD9EAF5), icon: AppColors.teal),
      'pink' => isDark
          ? (bg: AppColors.pink, icon: AppColors.ink)
          : (bg: const Color(0xFFF9DCEB), icon: AppColors.pink),
      'yellow' => isDark
          ? (bg: AppColors.yellow, icon: AppColors.ink)
          : (bg: const Color(0xFFFFEFC2), icon: const Color(0xFFB8860B)),
      _ => isDark
          ? (bg: AppColors.lime, icon: AppColors.ink)
          : (bg: const Color(0xFFE7F6C9), icon: const Color(0xFF5B8C00)),
    };
  }

  BoxDecoration _cardDecoration(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: isDark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
      ),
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
  }

  Widget _header(BuildContext context, bool isAr, StudentProfile? profile,
      int unreadCount) {
    final evening = DateTime.now().hour >= 18;
    return Container(
      margin: EdgeInsets.fromLTRB(
          16, MediaQuery.of(context).padding.top + 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.teal,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: AppColors.yellow,
            offset: Offset(5, 5),
            blurRadius: 0,
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr
                      ? (evening ? 'مساء الخير،' : 'صباح الخير،')
                      : (evening ? 'Bonsoir,' : 'Bonjour,'),
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  isAr ? 'مرحباً بك في الكلية' : 'Bienvenue au campus',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 26,
                  ),
                ),
                const SizedBox(height: 12),
                if (profile != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0x33000000),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.lime, width: 1.5),
                    ),
                    child: Text(
                      _groupLabel(profile, isAr),
                      style: const TextStyle(
                        color: AppColors.lime,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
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
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0x1AFFFFFF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0x40FFFFFF)),
                  ),
                  child: const Icon(Icons.notifications_outlined,
                      color: Colors.white),
                ),
                if (unreadCount > 0)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(
                        color: AppColors.pink,
                        shape: BoxShape.circle,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final decoration = BoxDecoration(
      color: isDark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
      ),
      boxShadow: const [
        BoxShadow(
          color: AppColors.yellow,
          offset: Offset(5, 5),
          blurRadius: 0,
        ),
      ],
    );
    if (next == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: decoration,
        child: Text(
          isAr
              ? 'لا توجد حصص قادمة هذا الأسبوع'
              : 'Aucune séance à venir cette semaine',
          style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
        ),
      );
    }
    final e = next.entry;
    final green = isDark ? AppColors.lime : const Color(0xFF65A30D);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF14506E)
                      : const Color(0xFFD6EAF3),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isAr ? 'الحصة القادمة' : 'Prochain cours',
                  style: TextStyle(
                    color: isDark ? AppColors.lime : AppColors.teal,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: green, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                _nextLabel(next, isAr),
                style: TextStyle(
                  color: green,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            isAr ? e.courseTitleAr : e.courseTitleFr,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 21,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.schedule_outlined,
                      size: 17, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      e.formattedTimeRange(),
                      style:
                          const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.place_outlined,
                      size: 17, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Text(
                    e.roomLabel,
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.class_outlined,
                      size: 17, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Text(
                    _sessionTypeLabel(e.sessionType, isAr),
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedProgress(
            value: next.progress,
            minHeight: 7,
            backgroundColor:
                isDark ? const Color(0xFF3A3542) : const Color(0xFFDCE9F2),
            color: AppColors.pink,
          ),
        ],
      ),
    );
  }

  Widget _quickTile(
    BuildContext context, {
    required IconData icon,
    required String kind,
    required String label,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = _tileColors(context, kind);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 6),
          decoration: _cardDecoration(context),
          child: Column(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colors.bg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: colors.icon, size: 32),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(
                    color: isDark ? AppColors.cream : AppColors.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _missRow(
    BuildContext context, {
    required IconData icon,
    required String kind,
    required String title,
    required String subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = _tileColors(context, kind);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: _cardDecoration(context),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: colors.bg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: colors.icon, size: 25),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isDark ? AppColors.cream : AppColors.ink,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 13),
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

  /// Small morning-briefing entry (student): one line from
  /// GET /ai/briefing when available, tap opens the AI compagnon.
  Widget _briefingEntry(
      BuildContext context, WidgetRef ref, bool isAr, bool isDark) {
    final chat = ref.watch(chatbotProvider(const ChatScope()));
    final b = chat.briefing;
    final fg = isDark ? AppColors.cream : AppColors.ink;
    final String subtitle;
    if (b == null) {
      subtitle = isAr
          ? 'برنامجك، أقرب DS، و Ftouri في بلاصة وحدة'
          : 'Ton jour, ton prochain DS et ton Ftouri en un coup d\'œil';
    } else {
      final parts = <String>[
        isAr
            ? '${b.sessionsToday.length} حصص اليوم'
            : '${b.sessionsToday.length} cours aujourd\'hui',
        if (b.nearestExam != null && b.nearestExam!.daysLeft != null)
          'DS ${b.nearestExam!.courseName} · '
              '${isAr ? 'بعد ${b.nearestExam!.daysLeft} أيام' : 'dans ${b.nearestExam!.daysLeft} j'}',
        if (b.ftouriBalance != null) 'Ftouri ${b.ftouriBalance}',
      ];
      subtitle = parts.join(' · ');
    }
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => context.push('/chatbot'),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : const Color(0xFFD6EAF3),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.teal, width: 1.2),
        ),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 20,
              backgroundColor: AppColors.teal,
              child: Icon(Icons.wb_sunny_outlined,
                  color: AppColors.lime, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? 'ملخص صباحك' : 'Ton briefing du matin',
                    style: TextStyle(
                        color: fg, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, height: 1.35)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.muted),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = isWideWidth(constraints.maxWidth);
                      // Wide desktop dashboard: next course + shortcuts
                      // on the left, Focus/calculator + « À ne pas
                      // manquer » on the right. Narrow: same single
                      // column as before, same order.
                      final mainCol = <Widget>[
                        FadeSlideIn(
                          blur: true,
                          child: _nextCourseCard(context, isAr, next),
                        ),
                        if (role == 'student') ...[
                          const SizedBox(height: 16),
                          _briefingEntry(context, ref, isAr, isDark),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _quickTile(
                              context,
                              icon: Icons.calendar_month_outlined,
                              kind: 'blue',
                              label: isAr ? 'جدول الأوقات' : 'Emploi du temps',
                              onTap: () => context.go('/timetable'),
                            ),
                            const SizedBox(width: 12),
                            _quickTile(
                              context,
                              icon: Icons.meeting_room_outlined,
                              kind: 'pink',
                              label: isAr ? 'قاعات فارغة' : 'Salles libres',
                              onTap: () => context.push('/rooms/free'),
                            ),
                            const SizedBox(width: 12),
                            _quickTile(
                              context,
                              icon: Icons.smart_toy_outlined,
                              kind: 'lime',
                              label: isAr ? 'المساعد الذكي' : 'Assistant IA',
                              onTap: () => context.push('/chatbot'),
                            ),
                            const SizedBox(width: 12),
                            _quickTile(
                              context,
                              icon: Icons.groups_outlined,
                              kind: 'yellow',
                              label: isAr ? 'النوادي' : 'Clubs',
                              onTap: () => context.push('/clubs'),
                            ),
                          ],
                        ),
                      ];
                      final sideCol = <Widget>[
                        if (!wide && (role == 'student' || role == 'professor'))
                          const SizedBox(height: 16),
                        if (role == 'student' || role == 'professor') ...[
                          _missRow(
                            context,
                            icon: Icons.timer_outlined,
                            kind: 'lime',
                            title: 'Focus / تركيز',
                            subtitle: isAr
                                ? 'Pomodoro + موسيقى للمراجعة'
                                : 'Pomodoro + musique pour réviser',
                            onTap: () => context.push('/pomodoro'),
                          ),
                          _missRow(
                            context,
                            icon: Icons.calculate_outlined,
                            kind: 'lime',
                            title: isAr ? 'Calculatrice علمية' : 'Calculatrice',
                            subtitle: isAr
                                ? 'Casio · تخدم offline'
                                : 'Casio · fonctionne offline',
                            onTap: () => context.push('/calculator'),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          isAr ? 'لا يفوتك' : 'À ne pas manquer',
                          style: TextStyle(
                            color: isDark ? AppColors.cream : AppColors.ink,
                            fontWeight: FontWeight.bold,
                            fontSize: 20,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (nextExam != null)
                          _missRow(
                            context,
                            icon: Icons.alarm_outlined,
                            kind: 'yellow',
                            title:
                                '${(isAr ? nextExam.courseTitleAr : nextExam.courseTitleFr).isNotEmpty ? (isAr ? nextExam.courseTitleAr : nextExam.courseTitleFr) : nextExam.courseCode} — ${_examWhen(nextExam.date, isAr)}',
                            subtitle:
                                '${nextExam.start} · ${nextExam.roomLabel}',
                            trailing: exams.remindedIds.contains(nextExam.id)
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: AppColors.lime,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      isAr ? 'تم ✓' : 'Rappel ✓',
                                      style: const TextStyle(
                                        color: AppColors.ink,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  )
                                : InkWell(
                                    onTap: () async {
                                      final err = await ref
                                          .read(examsProvider.notifier)
                                          .createReminder(nextExam);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(err ??
                                              (isAr
                                                  ? 'تمت إضافة التذكير'
                                                  : 'Rappel ajouté')),
                                        ),
                                      );
                                    },
                                    borderRadius: BorderRadius.circular(999),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: AppColors.yellow,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        isAr ? 'تذكير' : 'Rappel',
                                        style: const TextStyle(
                                          color: AppColors.ink,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                            onTap: () => context.push('/exams'),
                          ),
                        if (role != 'admin')
                          _missRow(
                            context,
                            icon: Icons.restaurant_outlined,
                            kind: 'lime',
                            title: isAr ? 'فطوري' : 'Ftouri',
                            subtitle: isAr
                                ? '${ftouri.balance} تذاكر متبقية'
                                : '${ftouri.balance} tickets restants',
                            trailing: const Icon(Icons.chevron_right,
                                color: AppColors.muted),
                            onTap: () => context.push('/ftouri'),
                          ),
                        if (latestAnn != null)
                          _missRow(
                            context,
                            icon: Icons.campaign_outlined,
                            kind: 'blue',
                            title: isAr
                                ? 'إعلان الإدارة'
                                : "Annonce de l'administration",
                            subtitle: (isAr
                                        ? latestAnn.titleAr
                                        : latestAnn.titleFr)
                                    .isNotEmpty
                                ? (isAr ? latestAnn.titleAr : latestAnn.titleFr)
                                : (isAr ? latestAnn.bodyAr : latestAnn.bodyFr),
                            trailing: const Icon(Icons.chevron_right,
                                color: AppColors.muted),
                            onTap: () => context.push('/announcements'),
                          ),
                      ];
                      if (!wide) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [...mainCol, ...sideCol],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 6,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: mainCol,
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: sideCol,
                            ),
                          ),
                        ],
                      );
                    },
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
