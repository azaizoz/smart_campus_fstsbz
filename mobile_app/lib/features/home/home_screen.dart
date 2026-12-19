import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/contracts/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../../core/widgets/v3_widgets.dart';
import '../account/account_sheet.dart';
import '../attendance/presence_provider.dart';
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

/// Écran Accueil Design V3 « Campus OS » : en-tête porcelaine/noir
/// avec le bouton noir QR « Présence » (uniquement ici), bascule
/// clair/noir, notifications et avatar compte,
/// carte prochain cours border-beam, tuiles glass transparentes,
/// briefing IA noir, présence, section « À ne pas manquer ».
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

  BoxDecoration _cardDecoration(BuildContext context) {
    final tokens = McTokens.of(context);
    return BoxDecoration(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: tokens.line),
      boxShadow: tokens.dark
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
    );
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

  Widget _header(BuildContext context, WidgetRef ref, bool isAr,
      StudentProfile? profile, int unreadCount) {
    final tokens = McTokens.of(context);
    final evening = DateTime.now().hour >= 18;
    final name = profile == null
        ? 'Mon Campus'
        : (isAr ? profile.fullNameAr : profile.fullNameFr);
    final firstName = name.trim().split(RegExp(r'\s+')).first;
    final isStudent = profile?.role == 'student';

    Widget glassButton({
      required IconData filled,
      required IconData outlined,
      required String tooltip,
      required VoidCallback onTap,
      bool badge = false,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              GlassIconTile(
                filled: filled,
                outlined: outlined,
                size: 46,
                iconSize: 23,
                radius: 16,
              ),
              if (badge)
                Positioned(
                  right: 9,
                  top: 9,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: tokens.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: tokens.surface, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: EdgeInsets.fromLTRB(
          16, MediaQuery.of(context).padding.top + 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: _cardDecoration(context).copyWith(
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar compte : même menu que l'onglet Plus.
              InkWell(
                onTap: () => showAccountSheet(context),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _initials(name),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr
                          ? '${evening ? 'مساء الخير' : 'صباح الخير'}، $firstName'
                          : '${evening ? 'Bonsoir' : 'Bonjour'}, $firstName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.muted,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isAr ? 'اليوم' : "Aujourd'hui",
                      style: TextStyle(
                        color: tokens.text,
                        fontWeight: FontWeight.w900,
                        fontSize: 24,
                        letterSpacing: -0.4,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              glassButton(
                filled: Icons.notifications_rounded,
                outlined: Icons.notifications_outlined,
                tooltip: isAr ? 'الإشعارات' : 'Notifications',
                badge: unreadCount > 0,
                onTap: () => context.push('/notifications'),
              ),
              const SizedBox(width: 9),
              glassButton(
                filled: tokens.dark
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                outlined: tokens.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                tooltip: isAr ? 'فاتح / Noir' : 'Clair / Noir',
                onTap: () {
                  ref.read(themeModeProvider.notifier).set(
                        tokens.dark ? ThemeMode.light : ThemeMode.dark,
                      );
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              // QR « Présence » : bouton noir, uniquement en haut de
              // l'Accueil (Design V3). Nulle part ailleurs.
              if (isStudent)
                Shimmer(
                  radius: 999,
                  child: Material(
                    color: AppColors.qrBlack,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      onTap: () => context.push('/attendance/scan'),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        height: 46,
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(13, 0, 17, 0),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.4),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.32),
                              blurRadius: 22,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const QrMark(size: 22),
                            const SizedBox(width: 8),
                            Text(
                              isAr ? 'الحضور' : 'Présence',
                              style: const TextStyle(
                                color: Color(0xFFFAFAFA),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (profile != null) ...[
                const SizedBox(width: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: tokens.theme.accentTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _groupLabel(profile, isAr),
                    style: TextStyle(
                      color: tokens.theme.accentDeep,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _nextCourseCard(BuildContext context, bool isAr, _NextSession? next) {
    final tokens = McTokens.of(context);
    final decoration = _cardDecoration(context).copyWith(
      borderRadius: BorderRadius.circular(24),
    );
    if (next == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: decoration,
        child: Text(
          isAr
              ? 'لا توجد حصص قادمة هذا الأسبوع'
              : 'Aucune séance à venir cette semaine',
          style: TextStyle(color: tokens.text, fontWeight: FontWeight.w600),
        ),
      );
    }
    final e = next.entry;
    return BorderBeam(
      radius: 24,
      child: Container(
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
                    color: tokens.theme.accentTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    isAr ? 'الحصة القادمة' : 'Prochain cours',
                    style: TextStyle(
                      color: tokens.theme.accentDeep,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                      color: tokens.accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  _nextLabel(next, isAr),
                  style: TextStyle(
                    color: tokens.accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              isAr ? e.courseTitleAr : e.courseTitleFr,
              style: TextStyle(
                color: tokens.text,
                fontWeight: FontWeight.w900,
                fontSize: 21,
                height: 1.25,
                letterSpacing: -0.3,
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
                    Icon(Icons.schedule_rounded, size: 17, color: tokens.muted),
                    const SizedBox(width: 6),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        e.formattedTimeRange(),
                        style: TextStyle(color: tokens.muted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.place_rounded, size: 17, color: tokens.muted),
                    const SizedBox(width: 6),
                    Text(
                      e.roomLabel,
                      style: TextStyle(color: tokens.muted, fontSize: 13),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.class_rounded, size: 17, color: tokens.muted),
                    const SizedBox(width: 6),
                    Text(
                      _sessionTypeLabel(e.sessionType, isAr),
                      style: TextStyle(color: tokens.muted, fontSize: 13),
                    ),
                  ],
                ),
                if (e.professorNameFr.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.person_rounded, size: 17, color: tokens.muted),
                      const SizedBox(width: 6),
                      Text(
                        isAr && e.professorNameAr.isNotEmpty
                            ? e.professorNameAr
                            : e.professorNameFr,
                        style: TextStyle(color: tokens.muted, fontSize: 13),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: next.progress,
                minHeight: 7,
                backgroundColor: tokens.line,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickTile(
    BuildContext context, {
    required IconData filled,
    required IconData outlined,
    required String label,
    required VoidCallback onTap,
  }) {
    final tokens = McTokens.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          decoration: _cardDecoration(context),
          child: Column(
            children: [
              GlassIconTile(filled: filled, outlined: outlined),
              const SizedBox(height: 9),
              SizedBox(
                height: 32,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(
                    color: tokens.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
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
    required IconData filled,
    required IconData outlined,
    required String title,
    required String subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    final tokens = McTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: _cardDecoration(context),
        child: Row(
          children: [
            GlassIconTile(
              filled: filled,
              outlined: outlined,
              size: 50,
              iconSize: 25,
              radius: 16,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: tokens.text,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: tokens.muted, fontSize: 13),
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

  /// Briefing IA (student): carte noire du preview, une ligne de
  /// GET /ai/briefing quand disponible, tap ouvre l'assistant.
  Widget _briefingEntry(BuildContext context, WidgetRef ref, bool isAr) {
    final chat = ref.watch(chatbotProvider(const ChatScope()));
    final b = chat.briefing;
    final tokens = McTokens.of(context);
    final String subtitle;
    if (b == null) {
      subtitle = isAr
          ? 'برنامجك، أقرب DS، و Ftouri في بلاصة وحدة'
          : "Ton jour, ton prochain DS et ton Ftouri en un coup d'œil";
    } else {
      final parts = <String>[
        isAr
            ? '${b.sessionsToday.length} حصص اليوم'
            : "${b.sessionsToday.length} cours aujourd'hui",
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
          color: AppColors.noir,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.lineDark),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.16),
                    Colors.white.withValues(alpha: 0.04),
                  ],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
              ),
              child: Icon(Icons.auto_awesome_rounded,
                  color: tokens.theme.accentNoir, size: 23),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? 'Briefing الـ AI' : 'Briefing IA',
                    style: const TextStyle(
                        color: Color(0xFFFAFAFA),
                        fontSize: 16,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Color(0xFFD4D4D8), height: 1.35)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFFA1A1AA)),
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
    final presence = ref.watch(presenceProvider).presence;
    final tokens = McTokens.of(context);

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
      extendBody: true,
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
                BlurFade(
                    index: 0,
                    child: _header(context, ref, isAr, profile, unreadCount)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 150),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BlurFade(
                          index: 1,
                          child: _nextCourseCard(context, isAr, next)),
                      if (role == 'student') ...[
                        const SizedBox(height: 16),
                        BlurFade(
                            index: 2,
                            child: _briefingEntry(context, ref, isAr)),
                      ],
                      const SizedBox(height: 16),
                      BlurFade(
                        index: 3,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _quickTile(
                              context,
                              filled: Icons.calendar_month_rounded,
                              outlined: Icons.calendar_month_outlined,
                              label: isAr ? 'الجدول' : 'Emploi',
                              onTap: () => context.go('/timetable'),
                            ),
                            const SizedBox(width: 10),
                            _quickTile(
                              context,
                              filled: Icons.bar_chart_rounded,
                              outlined: Icons.bar_chart_outlined,
                              label: isAr ? 'النتائج' : 'Notes',
                              onTap: () => context.go('/matieres'),
                            ),
                            const SizedBox(width: 10),
                            _quickTile(
                              context,
                              filled: Icons.groups_rounded,
                              outlined: Icons.groups_outlined,
                              label: isAr ? 'النوادي' : 'Clubs',
                              onTap: () => context.go('/clubs'),
                            ),
                            const SizedBox(width: 10),
                            _quickTile(
                              context,
                              filled: Icons.center_focus_strong_rounded,
                              outlined: Icons.center_focus_weak_outlined,
                              label: isAr ? 'تركيز' : 'Focus',
                              onTap: () => context.go('/pomodoro'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      BlurFade(
                        index: 4,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _quickTile(
                              context,
                              filled: Icons.meeting_room_rounded,
                              outlined: Icons.meeting_room_outlined,
                              label: isAr ? 'قاعات فارغة' : 'Salles libres',
                              onTap: () => context.push('/rooms/free'),
                            ),
                            const SizedBox(width: 10),
                            _quickTile(
                              context,
                              filled: Icons.smart_toy_rounded,
                              outlined: Icons.smart_toy_outlined,
                              label: isAr ? 'المساعد الذكي' : 'Assistant IA',
                              onTap: () => context.push('/chatbot'),
                            ),
                            const SizedBox(width: 10),
                            _quickTile(
                              context,
                              filled: Icons.alarm_rounded,
                              outlined: Icons.alarm_outlined,
                              label: isAr ? 'الامتحانات' : 'Examens',
                              onTap: () => context.push('/exams'),
                            ),
                            const SizedBox(width: 10),
                            _quickTile(
                              context,
                              filled: Icons.restaurant_rounded,
                              outlined: Icons.restaurant_outlined,
                              label: isAr ? 'فطوري' : 'Ftouri',
                              onTap: () => context.push('/ftouri'),
                            ),
                          ],
                        ),
                      ),
                      if (role == 'student') ...[
                        const SizedBox(height: 16),
                        BlurFade(
                          index: 5,
                          child: _missRow(
                            context,
                            filled: Icons.fact_check_rounded,
                            outlined: Icons.fact_check_outlined,
                            title: isAr ? 'حضوري' : 'Ma présence',
                            subtitle: presence.rate != null
                                ? (isAr
                                    ? '${presence.present} حاضر · ${presence.absent} غائب'
                                    : '${presence.present} présents · ${presence.absent} absents')
                                : (isAr
                                    ? 'تابع حضورك حصة بحصة'
                                    : 'Suis ta présence séance par séance'),
                            trailing: presence.rate != null
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: tokens.theme.accentTint,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${presence.rate}%',
                                      style: TextStyle(
                                        color: tokens.theme.accentDeep,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                      ),
                                    ),
                                  )
                                : Icon(Icons.chevron_right_rounded,
                                    color: tokens.muted),
                            onTap: () => context.push('/presence'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        isAr ? 'لا يفوتك' : 'À ne pas manquer',
                        style: TextStyle(
                          color: tokens.text,
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (nextExam != null)
                        _missRow(
                          context,
                          filled: Icons.alarm_rounded,
                          outlined: Icons.alarm_outlined,
                          title:
                              '${(isAr ? nextExam.courseTitleAr : nextExam.courseTitleFr).isNotEmpty ? (isAr ? nextExam.courseTitleAr : nextExam.courseTitleFr) : nextExam.courseCode} — ${_examWhen(nextExam.date, isAr)}',
                          subtitle: '${nextExam.start} · ${nextExam.roomLabel}',
                          trailing: exams.remindedIds.contains(nextExam.id)
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: tokens.theme.accentTint,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    isAr ? 'تم ✓' : 'Rappel ✓',
                                    style: TextStyle(
                                      color: tokens.theme.accentDeep,
                                      fontWeight: FontWeight.w800,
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
                                    ScaffoldMessenger.of(context).showSnackBar(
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
                                      color: tokens.primary,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      isAr ? 'تذكير' : 'Rappel',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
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
                          filled: Icons.restaurant_rounded,
                          outlined: Icons.restaurant_outlined,
                          title: isAr ? 'فطوري' : 'Ftouri',
                          subtitle: isAr
                              ? '${ftouri.balance} تذاكر متبقية'
                              : '${ftouri.balance} tickets restants',
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: tokens.muted),
                          onTap: () => context.push('/ftouri'),
                        ),
                      if (latestAnn != null)
                        _missRow(
                          context,
                          filled: Icons.campaign_rounded,
                          outlined: Icons.campaign_outlined,
                          title: isAr
                              ? 'إعلان الإدارة'
                              : "Annonce de l'administration",
                          subtitle: (isAr
                                      ? latestAnn.titleAr
                                      : latestAnn.titleFr)
                                  .isNotEmpty
                              ? (isAr ? latestAnn.titleAr : latestAnn.titleFr)
                              : (isAr ? latestAnn.bodyAr : latestAnn.bodyFr),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: tokens.muted),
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
