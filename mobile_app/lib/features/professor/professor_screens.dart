import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/contracts/models.dart';
import '../../core/theme/theme_provider.dart';
import '../auth/auth_provider.dart';
import '../clubs/clubs_provider.dart';
import '../cours/cours_provider.dart';
import '../exams/exams_provider.dart';
import '../notifications/notifications_provider.dart';
import '../pomodoro/pomodoro_provider.dart';
import '../timetable/timetable_provider.dart';
import 'prof_data.dart';
import 'prof_sheets.dart';
import 'prof_theme.dart';

// Shared small helpers -------------------------------------------------------

({Color bg, Color fg}) _typeColors(ProfPalette p, String type) =>
    switch (type.toUpperCase()) {
      'TD' => (bg: p.brassSoft, fg: p.brass),
      'TP' => (bg: p.greenSoft, fg: p.green),
      'DS' => (bg: p.brassSoft, fg: p.brass),
      'EXAMEN' || 'EXAM' => (bg: p.redSoft, fg: p.red),
      _ => (bg: p.petrolSoft, fg: p.petrol),
    };

String _typeLabel(String type, bool isAr) => switch (type.toUpperCase()) {
      'CM' => isAr ? 'درس' : 'Cours',
      _ => type.toUpperCase(),
    };

String _entryTitle(TimetableEntry e, bool isAr) =>
    isAr && e.courseTitleAr.isNotEmpty ? e.courseTitleAr : e.courseTitleFr;

const _dayNamesFr = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam'];
const _dayNamesAr = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت'
];
const _monthFr = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.'
];

String _shortDate(DateTime d, bool isAr) =>
    isAr ? '${d.day}/${d.month}' : '${d.day} ${_monthFr[d.month - 1]}';

Widget _appBar(BuildContext context, WidgetRef ref, String title,
    {String? subtitle}) {
  final p = ProfPalette.of(context);
  final isAr = ref.watch(localeProvider).languageCode == 'ar';
  final unread = ref.watch(notificationsProvider.select((s) => s.unreadCount));
  return Padding(
    padding:
        EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 12, 16, 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      color: p.ink, fontSize: 22, fontWeight: FontWeight.w800)),
              if (subtitle != null)
                Text(subtitle, style: TextStyle(color: p.muted, fontSize: 13)),
            ],
          ),
        ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              tooltip: isAr ? 'الإشعارات' : 'Notifications',
              icon: Icon(Icons.notifications_outlined, color: p.ink),
              onPressed: () => context.push('/notifications'),
            ),
            if (unread > 0)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                      color: p.red, borderRadius: BorderRadius.circular(999)),
                  child: Text(unread > 99 ? '99+' : '$unread',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

Widget _emptyCard(ProfPalette p, IconData icon, String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: p.card(),
      child: Column(
        children: [
          Icon(icon, color: p.muted, size: 30),
          const SizedBox(height: 8),
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13.5)),
        ],
      ),
    );

// ---------------------------------------------------------------------------
// Accueil professeur
// ---------------------------------------------------------------------------
class ProfHomeScreen extends ConsumerWidget {
  const ProfHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    profEnsureData(ref);
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final timetable = ref.watch(timetableProvider);
    final data = ref.watch(profDataProvider);
    final exams = ref.watch(examsProvider).exams;
    final now = DateTime.now();

    final name = profile == null
        ? ''
        : (isAr && profile.fullNameAr.isNotEmpty
            ? profile.fullNameAr
            : profile.fullNameFr);
    final department = profile == null
        ? ''
        : (isAr
            ? (profile.departmentNameAr ?? profile.departmentNameFr ?? '')
            : (profile.departmentNameFr ?? ''));

    // Next session (not cancelled), from the already-loaded timetable.
    TimetableEntry? next;
    DateTime? nextDate;
    for (final e in timetable.entries) {
      final date = profNextOccurrence(e, now);
      if (profIsCancelled(timetable.cancellations, e.id, date)) continue;
      final start = date.add(Duration(minutes: e.startMinute));
      final end = date.add(Duration(minutes: e.endMinute));
      if (end.isBefore(now)) continue;
      if (nextDate == null ||
          start.isBefore(nextDate.add(Duration(minutes: next!.startMinute)))) {
        next = e;
        nextDate = date;
      }
    }
    final todayEntries = profTodayEntries(timetable.entries);
    final upcomingExams = exams
        .where((e) =>
            e.isActive &&
            (DateTime.tryParse(e.date)?.isAfter(
                    DateTime(now.year, now.month, now.day)
                        .subtract(const Duration(days: 1))) ??
                false))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final nearestExam = upcomingExams.isEmpty ? null : upcomingExams.first;
    final latestPdfs = data.pdfs.where((e) => !e.isDraft).take(2).toList();

    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const ProfBottomNav(current: ProfTab.accueil),
      body: RefreshIndicator(
        color: p.petrol,
        onRefresh: () async {
          await Future.wait([
            ref.read(timetableProvider.notifier).loadTimetable(),
            ref.read(profDataProvider.notifier).ensureLoaded(force: true),
            ref.read(notificationsProvider.notifier).refresh(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _appBar(
              context,
              ref,
              isAr ? 'الرئيسية' : 'Accueil',
              subtitle:
                  '${isAr ? _dayNamesAr[(now.weekday - 1).clamp(0, 5)] : _dayNamesFr[(now.weekday - 1).clamp(0, 5)]} '
                  '${_shortDate(now, isAr)} · ${isAr ? 'الأسبوع الجاري' : 'Semaine en cours'}',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Hero
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: p.isDark
                            ? const [Color(0xFF14344A), Color(0xFF0F4A63)]
                            : const [Color(0xFF146B8A), Color(0xFF0F4A63)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor: Colors.white24,
                              child: Text(profInitials(name),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17)),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${now.hour >= 18 ? (isAr ? 'مساء الخير' : 'Bonsoir') : (isAr ? 'صباح الخير' : 'Bonjour')}, $name',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      'FST Sidi Bouzid',
                                      if (department.isNotEmpty) department,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 12.5),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF7ECD4),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(isAr ? 'أستاذ' : 'Professeur',
                                  style: const TextStyle(
                                      color: Color(0xFFA8741A),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            _heroStat('${data.classes.length}',
                                isAr ? 'الأقسام' : 'Classes'),
                            _heroStat('${data.studentTotal}',
                                isAr ? 'الطلبة' : 'Étudiants'),
                            _heroStat('${data.publishedCount}',
                                isAr ? 'PDF منشورة' : 'PDF publiés'),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Prochaine séance
                  ProfSectionTitle(
                      title: isAr ? 'الحصة الجاية' : 'Prochaine séance'),
                  if (next == null)
                    _emptyCard(
                        p,
                        Icons.event_available_outlined,
                        isAr
                            ? 'ما فماش حصص جاية في الجدول'
                            : 'Aucune séance à venir dans ton emploi')
                  else
                    _NextSessionCard(
                        entry: next,
                        date: nextDate!,
                        classes: data.classes,
                        isAr: isAr),

                  // Aujourd'hui
                  ProfSectionTitle(
                    title: isAr ? 'اليوم' : "Aujourd'hui",
                    actionLabel: isAr ? 'الجدول الكل' : 'Tout l\'emploi',
                    onAction: () => context.go('/timetable'),
                  ),
                  if (todayEntries.isEmpty)
                    _emptyCard(
                        p,
                        Icons.calendar_month_outlined,
                        isAr
                            ? 'ما عندكش حصص اليوم'
                            : "Pas de séance aujourd'hui")
                  else
                    Container(
                      decoration: p.card(),
                      child: Column(
                        children: [
                          for (var i = 0; i < todayEntries.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: p.line),
                            _TodayRow(
                              entry: todayEntries[i],
                              cancelled: profIsCancelled(
                                  timetable.cancellations,
                                  todayEntries[i].id,
                                  now),
                              classes: data.classes,
                              isAr: isAr,
                            ),
                          ],
                        ],
                      ),
                    ),

                  // À préparer (nearest DS / examen)
                  if (nearestExam != null) ...[
                    ProfSectionTitle(title: isAr ? 'لازم تحضّر' : 'À préparer'),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: p.card(color: p.brassSoft, border: p.line),
                      child: Row(
                        children: [
                          Icon(Icons.assignment_outlined, color: p.brass),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAr && nearestExam.courseTitleAr.isNotEmpty
                                      ? nearestExam.courseTitleAr
                                      : nearestExam.courseTitleFr,
                                  style: TextStyle(
                                      color: p.ink,
                                      fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  '${_shortDate(DateTime.parse(nearestExam.date), isAr)} · '
                                  '${nearestExam.start}–${nearestExam.end} · '
                                  '${profGroupLabel(nearestExam.groupId, data.classes)} · '
                                  '${nearestExam.roomLabel}',
                                  style:
                                      TextStyle(color: p.muted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          ProfButton(
                            label: isAr ? 'شوف' : 'Voir',
                            primary: false,
                            onPressed: () =>
                                context.go('/timetable?tab=devoirs'),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Concentration
                  ProfSectionTitle(title: isAr ? 'التركيز' : 'Concentration'),
                  _FocusCard(isAr: isAr),

                  // Derniers cours publiés
                  ProfSectionTitle(
                    title:
                        isAr ? 'آخر الدروس المنشورة' : 'Derniers cours publiés',
                    actionLabel: isAr ? 'دروسي' : 'Mes cours',
                    onAction: () => context.go('/mes-cours'),
                  ),
                  if (data.loading && data.pdfs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (latestPdfs.isEmpty)
                    _emptyCard(
                        p,
                        Icons.menu_book_outlined,
                        isAr
                            ? 'ما زلت ما نشرت حتى درس PDF'
                            : "Tu n'as encore publié aucun cours PDF")
                  else
                    for (final pdf in latestPdfs)
                      _PdfCard(
                        pdf: pdf,
                        subjectTitle: _subjectTitle(
                            timetable.entries, pdf.courseId, isAr),
                        classes: data.classes,
                        isAr: isAr,
                        compact: true,
                      ),
                  const SizedBox(height: 12),
                  ProfButton(
                    label: isAr ? 'انشر درس PDF' : 'Publier un PDF',
                    icon: Icons.upload_file_outlined,
                    expand: true,
                    onPressed: () => showProfUploadSheet(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroStat(String value, String label) => Expanded(
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800)),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(color: Colors.white70, fontSize: 11.5)),
            ],
          ),
        ),
      );
}

String _subjectTitle(List<TimetableEntry> entries, String courseId, bool isAr) {
  for (final e in entries) {
    if (e.courseId == courseId) return _entryTitle(e, isAr);
  }
  return courseId;
}

int _classStudentCount(
    List<ProfClass> classes, String groupId, String courseId) {
  for (final c in classes) {
    if (c.groupId == groupId && c.courseId == courseId) return c.studentCount;
  }
  return 0;
}

class _NextSessionCard extends StatelessWidget {
  const _NextSessionCard({
    required this.entry,
    required this.date,
    required this.classes,
    required this.isAr,
  });
  final TimetableEntry entry;
  final DateTime date;
  final List<ProfClass> classes;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final now = DateTime.now();
    final start = date.add(Duration(minutes: entry.startMinute));
    final end = date.add(Duration(minutes: entry.endMinute));
    final running = now.isAfter(start) && now.isBefore(end);
    final diff = start.difference(now);
    final countdown = running
        ? (isAr ? 'قاعدة توا' : 'En cours')
        : diff.inDays >= 1
            ? (isAr ? 'بعد ${diff.inDays} أيام' : 'dans ${diff.inDays} j')
            : diff.inHours >= 1
                ? (isAr
                    ? 'بعد ${diff.inHours} س ${diff.inMinutes % 60} دق'
                    : 'dans ${diff.inHours} h ${diff.inMinutes % 60} min')
                : (isAr
                    ? 'بعد ${diff.inMinutes} دقيقة'
                    : 'dans ${diff.inMinutes} min');
    final type = _typeColors(p, entry.sessionType);
    final students = _classStudentCount(classes, entry.groupId, entry.courseId);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: p.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProfTag(
                  label: _typeLabel(entry.sessionType, isAr),
                  bg: type.bg,
                  fg: type.fg),
              const SizedBox(width: 8),
              ProfTag(
                  label: countdown,
                  bg: running ? p.greenSoft : p.panel2,
                  fg: running ? p.green : p.muted,
                  icon: Icons.schedule_outlined),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${_entryTitle(entry, isAr)} — ${profGroupLabel(entry.groupId, classes)}',
            style: TextStyle(
                color: p.ink, fontSize: 16.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '${_shortDate(date, isAr)} · ${profTime(entry.startMinute)}–${profTime(entry.endMinute)} · '
            '${entry.roomLabel}${students > 0 ? ' · $students ${isAr ? 'طالب' : 'étudiants'}' : ''}',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ProfButton(
                  label: isAr ? 'افتح الـ QR' : 'Ouvrir le QR',
                  icon: Icons.qr_code_2_outlined,
                  expand: true,
                  onPressed: () => showProfQrSheet(context, entry),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ProfButton(
                  label: isAr ? 'الحضور' : 'Présence',
                  icon: Icons.fact_check_outlined,
                  primary: false,
                  expand: true,
                  onPressed: () => context.go(
                      '/classes?entry=${entry.id}&date=${profDateKey(date)}'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({
    required this.entry,
    required this.cancelled,
    required this.classes,
    required this.isAr,
  });
  final TimetableEntry entry;
  final bool cancelled;
  final List<ProfClass> classes;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final now = DateTime.now();
    final minutes = now.hour * 60 + now.minute;
    final done = minutes >= entry.endMinute;
    final current = minutes >= entry.startMinute && minutes < entry.endMinute;
    final dimmed = done || cancelled;
    return Opacity(
      opacity: dimmed ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            SizedBox(
              width: 46,
              child: Text(profTime(entry.startMinute),
                  style: TextStyle(
                      color: p.muted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700)),
            ),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cancelled
                    ? p.red
                    : current
                        ? p.green
                        : done
                            ? p.line
                            : p.petrol,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _entryTitle(entry, isAr),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                      decoration: cancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    '${profGroupLabel(entry.groupId, classes)} · ${entry.roomLabel} · '
                    '${profTime(entry.startMinute)}–${profTime(entry.endMinute)}',
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (cancelled)
              ProfTag(
                  label: isAr ? 'ملغاة' : 'Annulée', bg: p.redSoft, fg: p.red)
            else if (done)
              _ClosedPresenceTag(entry: entry, isAr: isAr)
            else if (current)
              ProfTag(
                  label: isAr ? 'توا' : 'En cours',
                  bg: p.greenSoft,
                  fg: p.green),
          ],
        ),
      ),
    );
  }
}

class _FocusCard extends ConsumerWidget {
  const _FocusCard({required this.isAr});
  final bool isAr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ProfPalette.of(context);
    // Select: rebuild only when running/label changes, not every second.
    final running = ref.watch(pomodoroProvider.select((s) => s.running));
    final activity = ref.watch(pomodoroProvider.select((s) => s.matiere));
    return InkWell(
      onTap: () => context.push('/pomodoro'),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: p.card(),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: p.petrolSoft, borderRadius: BorderRadius.circular(13)),
              child: Icon(Icons.timer_outlined, color: p.petrol),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Focus · Pomodoro',
                      style:
                          TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
                  Text(
                    running
                        ? (isAr
                            ? 'جلسة قاعدة تخدم${activity != null ? ' · $activity' : ''}'
                            : 'Session en cours${activity != null ? ' · $activity' : ''}')
                        : (isAr
                            ? 'تحضير، تصحيح، بحث — مع الموسيقى'
                            : 'Préparation, correction, recherche — en musique'),
                    style: TextStyle(color: p.muted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: p.muted),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Emploi professeur : Séances | Devoirs · DS & examens
// ---------------------------------------------------------------------------
class ProfEmploiScreen extends ConsumerStatefulWidget {
  const ProfEmploiScreen({super.key, this.initialDay, this.initialTab = 0});
  final int? initialDay;
  final int initialTab;
  @override
  ConsumerState<ProfEmploiScreen> createState() => _ProfEmploiScreenState();
}

class _ProfEmploiScreenState extends ConsumerState<ProfEmploiScreen> {
  late int _tab = widget.initialTab;
  late int _day = (widget.initialDay ?? DateTime.now().weekday).clamp(1, 6);

  Future<void> _cancel(TimetableEntry entry, DateTime date, bool isAr) async {
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final p = ProfPalette.of(dialogContext);
        return AlertDialog(
          backgroundColor: p.panel,
          title: Text(isAr ? 'إلغاء الحصة' : 'Annuler la séance',
              style: TextStyle(color: p.ink, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${_entryTitle(entry, isAr)} · ${_shortDate(date, isAr)} · '
                  '${profTime(entry.startMinute)}–${profTime(entry.endMinute)}',
                  style: TextStyle(color: p.muted, fontSize: 13)),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                style: TextStyle(color: p.ink),
                decoration: InputDecoration(
                  labelText: isAr ? 'السبب (اختياري)' : 'Raison (optionnel)',
                  labelStyle: TextStyle(color: p.muted),
                  filled: true,
                  fillColor: p.panel2,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: BorderSide(color: p.line)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: BorderSide(color: p.line)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(isAr ? 'رجوع' : 'Retour',
                  style: TextStyle(color: p.muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: p.red, foregroundColor: Colors.white),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(isAr ? 'ألغي الحصة' : 'Annuler la séance'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(apiClientProvider).postJson('/cancellations', {
        'timetableEntryId': entry.id,
        'occurrenceDate': profDateKey(date),
        'reason': reasonController.text.trim(),
      });
      await ref.read(timetableProvider.notifier).loadTimetable();
      if (mounted) {
        profSnack(
            context,
            isAr
                ? 'تلغات الحصة وأعلم الطلبة'
                : 'Séance annulée, étudiants notifiés');
      }
    } catch (_) {
      if (mounted) {
        profSnack(
            context,
            isAr
                ? 'ما نجمناش نلغي الحصة توا'
                : "Annulation impossible pour le moment");
      }
    }
  }

  Future<void> _restore(ClassCancellation cancellation, bool isAr) async {
    try {
      await ref
          .read(apiClientProvider)
          .deleteJson('/cancellations/${cancellation.id}');
      await ref.read(timetableProvider.notifier).loadTimetable();
      if (mounted) {
        profSnack(context, isAr ? 'رجعت الحصة' : 'Séance rétablie');
      }
    } catch (_) {
      if (mounted) {
        profSnack(context,
            isAr ? 'ما نجمناش نرجّع الحصة توا' : 'Rétablissement impossible');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    profEnsureData(ref);
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final timetable = ref.watch(timetableProvider);
    final classes = ref.watch(profDataProvider).classes;
    final monday = profWeekMonday(DateTime.now());
    final date = monday.add(Duration(days: _day - 1));
    final dayEntries = timetable.entries
        .where((e) => e.dayOfWeek == _day)
        .toList()
      ..sort((a, b) => a.startMinute.compareTo(b.startMinute));

    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const ProfBottomNav(current: ProfTab.emploi),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _appBar(context, ref, isAr ? 'الجدول' : 'Emploi',
              subtitle: isAr
                  ? 'حصصك والـ DS والامتحانات'
                  : 'Tes séances, DS et examens'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Segmented Séances / Devoirs
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                      color: p.panel2, borderRadius: BorderRadius.circular(13)),
                  child: Row(
                    children: [
                      for (final (index, label) in [
                        (0, isAr ? 'الحصص' : 'Séances'),
                        (
                          1,
                          isAr
                              ? 'الواجبات · DS والامتحانات'
                              : 'Devoirs · DS & examens'
                        ),
                      ])
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _tab = index),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: _tab == index
                                    ? p.panel
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: _tab == index
                                    ? Border.all(color: p.line)
                                    : null,
                              ),
                              child: Text(label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: _tab == index ? p.petrol : p.muted,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_tab == 0) ...[
                  SizedBox(
                    height: 52,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: 6,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        final day = i + 1;
                        final selected = _day == day;
                        final d = monday.add(Duration(days: i));
                        return InkWell(
                          onTap: () => setState(() => _day = day),
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            width: 58,
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: selected ? p.petrolSoft : p.panel,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                  color: selected ? p.petrol : p.line),
                            ),
                            child: Column(
                              children: [
                                Text(isAr ? _dayNamesAr[i] : _dayNamesFr[i],
                                    maxLines: 1,
                                    style: TextStyle(
                                        color: selected ? p.petrol : p.muted,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700)),
                                Text('${d.day}',
                                    style: TextStyle(
                                        color: selected ? p.petrol : p.ink,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (timetable.loading && timetable.entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (dayEntries.isEmpty)
                    _emptyCard(
                        p,
                        Icons.event_available_outlined,
                        isAr
                            ? 'ما فماش حصص في النهار هذا'
                            : 'Aucune séance ce jour-là')
                  else
                    for (final entry in dayEntries)
                      _SessionCard(
                        entry: entry,
                        date: date,
                        cancellation: profCancellation(
                            timetable.cancellations, entry.id, date),
                        classes: classes,
                        isAr: isAr,
                        onCancel: () => _cancel(entry, date, isAr),
                        onRestore: (c) => _restore(c, isAr),
                      ),
                ] else
                  _DevoirsList(classes: classes, isAr: isAr),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.entry,
    required this.date,
    required this.cancellation,
    required this.classes,
    required this.isAr,
    required this.onCancel,
    required this.onRestore,
  });
  final TimetableEntry entry;
  final DateTime date;
  final ClassCancellation? cancellation;
  final List<ProfClass> classes;
  final bool isAr;
  final VoidCallback onCancel;
  final void Function(ClassCancellation) onRestore;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final cancelled = cancellation != null;
    final type = _typeColors(p, entry.sessionType);
    return Opacity(
      opacity: cancelled ? 0.62 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.all(15),
        decoration: p.card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                    '${profTime(entry.startMinute)} – ${profTime(entry.endMinute)}',
                    style: TextStyle(
                        color: p.petrol,
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                const SizedBox(width: 9),
                ProfTag(
                    label: _typeLabel(entry.sessionType, isAr),
                    bg: type.bg,
                    fg: type.fg),
                if (cancelled) ...[
                  const SizedBox(width: 7),
                  ProfTag(
                      label: isAr ? 'ملغاة' : 'Annulée',
                      bg: p.redSoft,
                      fg: p.red),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(_entryTitle(entry, isAr),
                style: TextStyle(
                    color: p.ink,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    decoration: cancelled ? TextDecoration.lineThrough : null)),
            const SizedBox(height: 3),
            Text(
              '${profGroupLabel(entry.groupId, classes)} · ${entry.roomLabel}'
              '${cancelled && cancellation!.reason.isNotEmpty ? ' · ${cancellation!.reason}' : ''}',
              style: TextStyle(color: p.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            if (cancelled)
              ProfButton(
                label: isAr ? 'رجّع الحصة' : 'Rétablir la séance',
                icon: Icons.undo_outlined,
                primary: false,
                expand: true,
                onPressed: () => onRestore(cancellation!),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: ProfButton(
                      label: isAr ? 'QR الحضور' : 'QR présence',
                      icon: Icons.qr_code_2_outlined,
                      expand: true,
                      onPressed: () => showProfQrSheet(context, entry),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ProfButton(
                      label: isAr ? 'ألغي الحصة' : 'Annuler la séance',
                      icon: Icons.event_busy_outlined,
                      danger: true,
                      expand: true,
                      onPressed: onCancel,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DevoirsList extends ConsumerWidget {
  const _DevoirsList({required this.classes, required this.isAr});
  final List<ProfClass> classes;
  final bool isAr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ProfPalette.of(context);
    final examsState = ref.watch(examsProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exams = examsState.exams
        .where((e) =>
            e.isActive &&
            (DateTime.tryParse(e.date)
                    ?.isAfter(today.subtract(const Duration(days: 1))) ??
                false))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (examsState.loading && exams.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (exams.isEmpty) {
      return _emptyCard(
          p,
          Icons.assignment_outlined,
          isAr
              ? 'ما فماش DS ولا امتحانات جايين'
              : 'Aucun DS ni examen à venir');
    }
    return Column(
      children: [
        for (final exam in exams)
          Builder(builder: (context) {
            final isDs = exam.courseCode.toUpperCase().contains('DS') ||
                exam.courseTitleFr.toLowerCase().contains(' ds');
            final type = _typeColors(p, isDs ? 'DS' : 'EXAMEN');
            final date = DateTime.tryParse(exam.date);
            return Container(
              margin: const EdgeInsets.only(bottom: 11),
              padding: const EdgeInsets.all(15),
              decoration: p.card(),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                        color: type.bg,
                        borderRadius: BorderRadius.circular(13)),
                    child: Column(
                      children: [
                        Text(date == null ? '—' : '${date.day}',
                            style: TextStyle(
                                color: type.fg,
                                fontSize: 17,
                                fontWeight: FontWeight.w800)),
                        Text(
                            date == null
                                ? ''
                                : (isAr
                                    ? '${date.month}'
                                    : _monthFr[date.month - 1]),
                            style: TextStyle(color: type.fg, fontSize: 11)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ProfTag(
                                label:
                                    isDs ? 'DS' : (isAr ? 'امتحان' : 'Examen'),
                                bg: type.bg,
                                fg: type.fg),
                            const SizedBox(width: 8),
                            Text('${exam.start}–${exam.end}',
                                style: TextStyle(
                                    color: p.muted,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isAr && exam.courseTitleAr.isNotEmpty
                              ? exam.courseTitleAr
                              : exam.courseTitleFr,
                          style: TextStyle(
                              color: p.ink, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${profGroupLabel(exam.groupId, classes)} · ${exam.roomLabel}',
                          style: TextStyle(color: p.muted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Mes cours
// ---------------------------------------------------------------------------
class ProfCoursScreen extends ConsumerStatefulWidget {
  const ProfCoursScreen({super.key});
  @override
  ConsumerState<ProfCoursScreen> createState() => _ProfCoursScreenState();
}

class _ProfCoursScreenState extends ConsumerState<ProfCoursScreen> {
  String _filter = 'all'; // all | drafts | groupId

  @override
  Widget build(BuildContext context) {
    profEnsureData(ref);
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final data = ref.watch(profDataProvider);
    final entries = ref.watch(timetableProvider).entries;
    final groupIds = <String>{for (final c in data.classes) c.groupId};
    final pdfs = data.pdfs.where((pdf) {
      if (_filter == 'all') return true;
      if (_filter == 'drafts') return pdf.isDraft;
      return pdf.groupIds.isEmpty || pdf.groupIds.contains(_filter);
    }).toList();

    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const ProfBottomNav(current: ProfTab.cours),
      body: RefreshIndicator(
        color: p.petrol,
        onRefresh: () =>
            ref.read(profDataProvider.notifier).ensureLoaded(force: true),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _appBar(context, ref, isAr ? 'دروسي' : 'Mes cours',
                subtitle: isAr
                    ? 'الـ PDF متاعك، المنشورة والمسودّات'
                    : 'Tes PDF publiés et brouillons'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Dashed upload zone
                  InkWell(
                    onTap: () => showProfUploadSheet(context),
                    borderRadius: BorderRadius.circular(18),
                    child: CustomPaint(
                      painter: _DashedBorderPainter(p.petrol),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 22),
                        decoration: BoxDecoration(
                          color: p.petrolSoft.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            Icon(Icons.upload_file_outlined,
                                color: p.petrol, size: 30),
                            const SizedBox(height: 8),
                            Text(isAr ? 'زيد درس PDF' : 'Ajouter un cours PDF',
                                style: TextStyle(
                                    color: p.petrol,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text(
                                isAr
                                    ? 'اختار الملف، المادة والأقسام المستقبلة'
                                    : 'Choisis le fichier, la matière et les classes',
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: p.muted, fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: p.card(color: p.brassSoft),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.smart_toy_outlined,
                            color: p.brass, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'المساعد الذكي يجاوب الطلبة كان من الدروس المنشورة، مع رقم الصفحة [صفحة N]. المسودّات ما يشوفهم حد وما يستعملهمش.'
                                : "L'assistant IA répond aux étudiants uniquement à partir des PDF publiés, avec le numéro de page [page N]. Les brouillons restent invisibles et inutilisés.",
                            style: TextStyle(
                                color: p.ink, fontSize: 12.5, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _filterChip(p, 'all', isAr ? 'الكل' : 'Tous'),
                        _filterChip(
                            p, 'drafts', isAr ? 'المسودّات' : 'Brouillons'),
                        for (final groupId in groupIds)
                          _filterChip(p, groupId,
                              profGroupLabel(groupId, data.classes)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (data.loading && data.pdfs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (data.failed && data.pdfs.isEmpty)
                    Column(
                      children: [
                        _emptyCard(
                            p,
                            Icons.cloud_off_outlined,
                            isAr
                                ? 'ما نجمناش نجيبو دروسك توا'
                                : 'Impossible de charger tes cours'),
                        const SizedBox(height: 10),
                        ProfButton(
                          label: isAr ? 'عاود' : 'Réessayer',
                          primary: false,
                          onPressed: () => ref
                              .read(profDataProvider.notifier)
                              .ensureLoaded(force: true),
                        ),
                      ],
                    )
                  else if (pdfs.isEmpty)
                    _emptyCard(
                        p,
                        Icons.menu_book_outlined,
                        _filter == 'drafts'
                            ? (isAr ? 'ما عندكش مسودّات' : 'Aucun brouillon')
                            : (isAr
                                ? 'ما زلت ما بعثت حتى درس PDF'
                                : "Tu n'as encore envoyé aucun cours PDF"))
                  else
                    for (final pdf in pdfs)
                      _PdfCard(
                        pdf: pdf,
                        subjectTitle:
                            _subjectTitle(entries, pdf.courseId, isAr),
                        classes: data.classes,
                        isAr: isAr,
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(ProfPalette p, String value, String label) {
    final selected = _filter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _filter = value),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? p.petrolSoft : p.panel,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? p.petrol : p.line),
          ),
          child: Text(label,
              style: TextStyle(
                  color: selected ? p.petrol : p.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18));
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + 7;
        canvas.drawPath(
            metric.extractPath(distance, next.clamp(0, metric.length)), paint);
        distance = next + 5;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}

class _PdfCard extends ConsumerWidget {
  const _PdfCard({
    required this.pdf,
    required this.subjectTitle,
    required this.classes,
    required this.isAr,
    this.compact = false,
  });
  final CoursPdf pdf;
  final String subjectTitle;
  final List<ProfClass> classes;
  final bool isAr;
  final bool compact;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final path =
        await ref.read(coursProvider(pdf.courseId).notifier).ensureLocal(pdf);
    if (!context.mounted) return;
    if (path == null) {
      profSnack(
          context,
          isAr
              ? 'ما نجمناش نحلّو الملف توا'
              : "Impossible d'ouvrir le fichier");
      return;
    }
    context.push('/cours/view', extra: {'path': path, 'title': pdf.title});
  }

  Future<void> _replace(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    final file = picked?.files.single;
    if (file == null || file.path == null || !context.mounted) return;
    final ok = await ref.read(coursProvider(pdf.courseId).notifier).replacePdf(
          pdf,
          filePath: file.path!,
          fileName: file.name,
        );
    if (!context.mounted) return;
    if (ok) {
      await ref.read(profDataProvider.notifier).refreshPdfs();
      if (context.mounted) {
        profSnack(context, isAr ? 'تبدّل الملف' : 'Fichier remplacé');
      }
    } else {
      profSnack(context,
          isAr ? 'ما نجمناش نبدّلو الملف توا' : 'Remplacement impossible');
    }
  }

  Future<void> _togglePublish(BuildContext context, WidgetRef ref) async {
    final publish = pdf.isDraft;
    final ok = await ref.read(coursProvider(pdf.courseId).notifier).updatePdf(
          pdf,
          status: publish ? 'published' : 'draft',
          groupIds: pdf.groupIds,
        );
    if (!context.mounted) return;
    if (ok) {
      await ref.read(profDataProvider.notifier).refreshPdfs();
      if (context.mounted) {
        profSnack(
            context,
            publish
                ? (isAr ? 'تنشر الدرس' : 'Cours publié')
                : (isAr ? 'رجع مسودّة' : 'Remis en brouillon'));
      }
    } else {
      profSnack(context,
          isAr ? 'ما نجمناش نبدّلو الحالة توا' : 'Changement impossible');
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final p = ProfPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: p.panel,
        title: Text(isAr ? 'نحّي الدرس؟' : 'Retirer le cours ?',
            style: TextStyle(color: p.ink, fontSize: 16)),
        content: Text(
            isAr
                ? '«${pdf.title}» يتنحّى نهائياً والطلبة ما عادش يشوفوه.'
                : '« ${pdf.title} » sera supprimé définitivement.',
            style: TextStyle(color: p.muted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler',
                style: TextStyle(color: p.muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: p.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'نحّيه' : 'Retirer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final ok = await ref.read(coursProvider(pdf.courseId).notifier).delete(pdf);
    if (!context.mounted) return;
    if (ok) {
      await ref.read(profDataProvider.notifier).refreshPdfs();
      if (context.mounted) {
        profSnack(context, isAr ? 'تنحّى الدرس' : 'Cours retiré');
      }
    } else {
      profSnack(
          context, isAr ? 'ما نجمناش ننحّيوه توا' : 'Suppression impossible');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ProfPalette.of(context);
    final date = DateTime.tryParse(pdf.createdAt ?? '');
    final groupsLabel = pdf.groupIds.isEmpty
        ? (isAr ? 'الأقسام الكل' : 'Toutes les classes')
        : pdf.groupIds.map((g) => profGroupLabel(g, classes)).join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(14),
      decoration: p.card(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: p.redSoft, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.picture_as_pdf, color: p.red, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pdf.title.isNotEmpty ? pdf.title : pdf.fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: p.ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text('$subjectTitle · $groupsLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.muted, fontSize: 12.5)),
                const SizedBox(height: 3),
                Text(
                  [
                    if (pdf.pages > 0)
                      isAr ? '${pdf.pages} صفحة' : '${pdf.pages} pages',
                    pdf.sizeLabel,
                    if (date != null) _shortDate(date, isAr),
                    if (!pdf.textExtracted)
                      isAr ? 'نص غير قابل للقراءة' : 'texte non extractible',
                  ].join(' · '),
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ProfTag(
                      label: pdf.isDraft
                          ? (isAr ? 'مسودّة' : 'Brouillon')
                          : (isAr ? 'منشور' : 'Publié'),
                      bg: pdf.isDraft ? p.brassSoft : p.greenSoft,
                      fg: pdf.isDraft ? p.brass : p.green,
                    ),
                    if (!pdf.isDraft && !compact) ...[
                      const SizedBox(width: 10),
                      Icon(Icons.visibility_outlined, size: 15, color: p.muted),
                      const SizedBox(width: 3),
                      Text('${pdf.viewCount}',
                          style: TextStyle(color: p.muted, fontSize: 12)),
                      const SizedBox(width: 9),
                      Icon(Icons.download_outlined, size: 15, color: p.muted),
                      const SizedBox(width: 3),
                      Text('${pdf.downloadCount}',
                          style: TextStyle(color: p.muted, fontSize: 12)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: p.muted),
            color: p.panel,
            onSelected: (value) {
              switch (value) {
                case 'open':
                  _open(context, ref);
                case 'replace':
                  _replace(context, ref);
                case 'edit':
                  showProfEditPdfSheet(context, pdf);
                case 'toggle':
                  _togglePublish(context, ref);
                case 'delete':
                  _delete(context, ref);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                  value: 'open',
                  child: Text(isAr ? 'معاينة' : 'Aperçu',
                      style: TextStyle(color: p.ink))),
              PopupMenuItem(
                  value: 'replace',
                  child: Text(isAr ? 'بدّل الملف' : 'Remplacer le fichier',
                      style: TextStyle(color: p.ink))),
              PopupMenuItem(
                  value: 'edit',
                  child: Text(isAr ? 'عدّل الأقسام' : 'Modifier les classes',
                      style: TextStyle(color: p.ink))),
              PopupMenuItem(
                  value: 'toggle',
                  child: Text(
                      pdf.isDraft
                          ? (isAr ? 'انشر' : 'Publier')
                          : (isAr ? 'رجّع مسودّة' : 'Remettre en brouillon'),
                      style: TextStyle(color: p.ink))),
              PopupMenuItem(
                  value: 'delete',
                  child: Text(isAr ? 'نحّيه' : 'Retirer',
                      style: TextStyle(color: p.red))),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Classes + feuille de présence
// ---------------------------------------------------------------------------
class ProfClassesScreen extends ConsumerStatefulWidget {
  const ProfClassesScreen({super.key, this.initialEntryId, this.initialDate});
  final String? initialEntryId;
  final String? initialDate;
  @override
  ConsumerState<ProfClassesScreen> createState() => _ProfClassesScreenState();
}

class _ProfClassesScreenState extends ConsumerState<ProfClassesScreen> {
  String? _selectedKey;
  String? _entryId;
  late DateTime _date;
  ProfSheet? _sheet;
  bool _sheetLoading = false;
  bool _sheetFailed = false;

  @override
  void initState() {
    super.initState();
    _entryId = widget.initialEntryId;
    _date = DateTime.tryParse(widget.initialDate ?? '') ?? DateTime.now();
  }

  Future<void> _loadSheet() async {
    final entryId = _entryId;
    if (entryId == null) return;
    setState(() {
      _sheetLoading = true;
      _sheetFailed = false;
    });
    final sheet = await ref
        .read(profDataProvider.notifier)
        .loadSheet(entryId, profDateKey(_date));
    if (!mounted) return;
    setState(() {
      _sheet = sheet;
      _sheetLoading = false;
      _sheetFailed = sheet == null;
    });
  }

  void _selectClass(ProfClass cls) {
    setState(() {
      _selectedKey = cls.key;
      final next = cls.nextSession;
      _entryId = next?.timetableEntryId ??
          (cls.entries.isEmpty ? null : cls.entries.first.timetableEntryId);
      _date = DateTime.tryParse(cls.nextSessionDate ?? '') ?? DateTime.now();
      _sheet = null;
    });
    _loadSheet();
  }

  Future<void> _mark(ProfSheetStudent student, String status) async {
    final sheet = _sheet;
    final entryId = _entryId;
    if (sheet == null || entryId == null || sheet.cancelled) return;
    final previous = sheet;
    // Instant local update, server confirms (audit server-side).
    setState(() {
      _sheet = ProfSheet(
        timetableEntryId: sheet.timetableEntryId,
        sessionDate: sheet.sessionDate,
        cancelled: sheet.cancelled,
        students: [
          for (final s in sheet.students)
            s.uid == student.uid ? s.copyWith(status: status) : s,
        ],
      );
    });
    final fresh = await ref
        .read(profDataProvider.notifier)
        .mark(entryId, profDateKey(_date), student.uid, status);
    if (!mounted) return;
    if (fresh == null) {
      setState(() => _sheet = previous);
      final isAr = ref.read(localeProvider).languageCode == 'ar';
      profSnack(
          context,
          isAr
              ? 'ما تسجّلش الحضور، عاود'
              : "Présence non enregistrée, réessaie");
    } else {
      setState(() => _sheet = fresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    profEnsureData(ref);
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final data = ref.watch(profDataProvider);
    final entries = ref.watch(timetableProvider).entries;

    // Deep link / first class auto-select (once data arrives).
    if (_selectedKey == null && data.classes.isNotEmpty) {
      ProfClass? initial;
      for (final c in data.classes) {
        if (c.entries.any((e) => e.timetableEntryId == _entryId)) {
          initial = c;
          break;
        }
      }
      initial ??= data.classes.first;
      _selectedKey = initial.key;
      _entryId ??= initial.nextSession?.timetableEntryId ??
          (initial.entries.isEmpty
              ? null
              : initial.entries.first.timetableEntryId);
      if (widget.initialDate == null && initial.nextSessionDate != null) {
        _date = DateTime.tryParse(initial.nextSessionDate!) ?? _date;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _sheet == null && !_sheetLoading) _loadSheet();
      });
    }

    final selected =
        data.classes.where((c) => c.key == _selectedKey).firstOrNull;
    final selectedEntry = entries.where((e) => e.id == _entryId).firstOrNull;

    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const ProfBottomNav(current: ProfTab.classes),
      body: RefreshIndicator(
        color: p.petrol,
        onRefresh: () async {
          await ref.read(profDataProvider.notifier).ensureLoaded(force: true);
          await _loadSheet();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _appBar(context, ref, isAr ? 'الأقسام' : 'Classes',
                subtitle: isAr
                    ? 'الحضور والغياب متاع أقسامك'
                    : 'Présence de tes classes'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (data.loading && data.classes.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (data.classes.isEmpty)
                    _emptyCard(
                        p,
                        Icons.groups_outlined,
                        isAr
                            ? 'ما عندكش أقسام في الجدول'
                            : 'Aucune classe dans ton emploi')
                  else
                    for (final cls in data.classes)
                      _ClassCard(
                        cls: cls,
                        selected: cls.key == _selectedKey,
                        isAr: isAr,
                        onTap: () => _selectClass(cls),
                      ),
                  if (selected != null) ...[
                    ProfSectionTitle(
                      title: isAr
                          ? 'ورقة الحضور — ${selected.groupLabel(isAr)}'
                          : 'Feuille de présence — ${selected.groupLabel(isAr)}',
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: Icon(Icons.chevron_left, color: p.petrol),
                          onPressed: () {
                            setState(() => _date =
                                _date.subtract(const Duration(days: 7)));
                            _loadSheet();
                          },
                        ),
                        Expanded(
                          child: Text(
                            '${isAr ? _dayNamesAr[(_date.weekday - 1).clamp(0, 5)] : _dayNamesFr[(_date.weekday - 1).clamp(0, 5)]} '
                            '${_shortDate(_date, isAr)}'
                            '${selectedEntry != null ? ' · ${profTime(selectedEntry.startMinute)}–${profTime(selectedEntry.endMinute)} · ${selectedEntry.roomLabel}' : ''}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: p.ink, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.chevron_right, color: p.petrol),
                          onPressed: () {
                            setState(() =>
                                _date = _date.add(const Duration(days: 7)));
                            _loadSheet();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (selectedEntry != null &&
                        profDateKey(_date) == profDateKey(DateTime.now()))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: ProfButton(
                          label:
                              isAr ? 'افتح QR الحضور' : 'Ouvrir le QR présence',
                          icon: Icons.qr_code_2_outlined,
                          expand: true,
                          onPressed: () =>
                              showProfQrSheet(context, selectedEntry),
                        ),
                      ),
                    if (_sheetLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 30),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_sheetFailed)
                      Column(
                        children: [
                          _emptyCard(
                              p,
                              Icons.cloud_off_outlined,
                              isAr
                                  ? 'ما نجمناش نجيبو ورقة الحضور'
                                  : 'Impossible de charger la feuille'),
                          const SizedBox(height: 10),
                          ProfButton(
                              label: isAr ? 'عاود' : 'Réessayer',
                              primary: false,
                              onPressed: _loadSheet),
                        ],
                      )
                    else if (_sheet != null)
                      _SheetView(
                        sheet: _sheet!,
                        isAr: isAr,
                        onMark: _mark,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClassCard extends StatelessWidget {
  const _ClassCard({
    required this.cls,
    required this.selected,
    required this.isAr,
    required this.onTap,
  });
  final ProfClass cls;
  final bool selected;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final next = cls.nextSession;
    final nextDate = DateTime.tryParse(cls.nextSessionDate ?? '');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.all(15),
        decoration: p.card(border: selected ? p.petrol : p.line),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(cls.groupLabel(isAr),
                      style: TextStyle(
                          color: p.ink,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800)),
                ),
                if (cls.presenceRate != null)
                  ProfTag(
                    label: isAr
                        ? 'الحضور ${cls.presenceRate}%'
                        : 'Présence ${cls.presenceRate}%',
                    bg: cls.presenceRate! >= 70 ? p.greenSoft : p.brassSoft,
                    fg: cls.presenceRate! >= 70 ? p.green : p.brass,
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(cls.title(isAr),
                style: TextStyle(color: p.petrol, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(
              '${cls.studentCount} ${isAr ? 'طالب' : 'étudiants'}'
              '${next != null ? ' · ${next.roomLabel}' : ''}'
              '${nextDate != null && next != null ? ' · ${isAr ? 'الحصة الجاية' : 'Prochaine'} ${_shortDate(nextDate, isAr)} ${profTime(next.startMinute)}' : ''}',
              style: TextStyle(color: p.muted, fontSize: 12.5),
            ),
            if (cls.presenceRate != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: cls.presenceRate! / 100,
                  minHeight: 6,
                  color: p.green,
                  backgroundColor: p.panel2,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SheetView extends StatelessWidget {
  const _SheetView({
    required this.sheet,
    required this.isAr,
    required this.onMark,
  });
  final ProfSheet sheet;
  final bool isAr;
  final void Function(ProfSheetStudent, String) onMark;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    if (sheet.cancelled) {
      return _emptyCard(p, Icons.event_busy_outlined,
          isAr ? 'الحصة هذي ملغاة في النهار هذا' : 'Séance annulée ce jour-là');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ProfTag(
                label: isAr
                    ? 'الحاضرون ${sheet.present}'
                    : 'Présents ${sheet.present}',
                bg: p.greenSoft,
                fg: p.green),
            ProfTag(
                label: isAr
                    ? 'الغائبون ${sheet.absent}'
                    : 'Absents ${sheet.absent}',
                bg: p.redSoft,
                fg: p.red),
            ProfTag(
                label: isAr
                    ? 'ما تعلّموش ${sheet.unmarked}'
                    : 'Non marqués ${sheet.unmarked}',
                bg: p.panel2,
                fg: p.muted),
          ],
        ),
        const SizedBox(height: 12),
        if (sheet.students.isEmpty)
          _emptyCard(
              p,
              Icons.groups_outlined,
              isAr
                  ? 'ما فماش طلبة في القسم'
                  : 'Aucun étudiant dans cette classe')
        else
          Container(
            decoration: p.card(),
            child: Column(
              children: [
                for (var i = 0; i < sheet.students.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  _SheetRow(
                    student: sheet.students[i],
                    isAr: isAr,
                    onMark: onMark,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.student,
    required this.isAr,
    required this.onMark,
  });
  final ProfSheetStudent student;
  final bool isAr;
  final void Function(ProfSheetStudent, String) onMark;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final name = student.name(isAr);
    Widget toggle(String status, String label, Color bg, Color fg) {
      final active = student.status == status;
      return InkWell(
        // Tap again to return to unmarked (never silently absent).
        onTap: () => onMark(student, active ? 'unmarked' : status),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active ? bg : p.panel2,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? fg : p.line),
          ),
          child: Text(label,
              style: TextStyle(
                  color: active ? fg : p.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor:
                student.status == 'unmarked' ? p.panel2 : p.petrolSoft,
            child: Text(profInitials(name),
                style: TextStyle(
                    color: student.status == 'unmarked' ? p.muted : p.petrol,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                Row(
                  children: [
                    if (student.studentCode.isNotEmpty)
                      Text(student.studentCode,
                          style: TextStyle(color: p.muted, fontSize: 11.5)),
                    if (student.absenceTotal > 0) ...[
                      const SizedBox(width: 7),
                      Text(
                        isAr
                            ? '${student.absenceTotal} غياب'
                            : '${student.absenceTotal} absence${student.absenceTotal > 1 ? 's' : ''}',
                        style: TextStyle(
                          color: student.absenceTotal >= 3 ? p.red : p.muted,
                          fontSize: 11.5,
                          fontWeight: student.absenceTotal >= 3
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          toggle('present', isAr ? 'حاضر' : 'Présent', p.greenSoft, p.green),
          const SizedBox(width: 7),
          toggle('absent', isAr ? 'غائب' : 'Absent', p.redSoft, p.red),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Plus professeur
// ---------------------------------------------------------------------------
class ProfPlusScreen extends ConsumerWidget {
  const ProfPlusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    profEnsureData(ref);
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final data = ref.watch(profDataProvider);
    final unread =
        ref.watch(notificationsProvider.select((s) => s.unreadCount));
    final clubs = ref.watch(clubsProvider).clubs;
    final memberClubs = clubs.where((c) => c.isMember).length;
    final themeMode = ref.watch(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final name = profile == null
        ? ''
        : (isAr && profile.fullNameAr.isNotEmpty
            ? profile.fullNameAr
            : profile.fullNameFr);
    final department = profile == null
        ? ''
        : (isAr
            ? (profile.departmentNameAr ?? profile.departmentNameFr ?? '')
            : (profile.departmentNameFr ?? ''));

    Widget row({
      required IconData icon,
      required String label,
      String? subtitle,
      Widget? trailing,
      VoidCallback? onTap,
      bool danger = false,
    }) {
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: danger ? p.redSoft : p.petrolSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: danger ? p.red : p.petrol, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(
                            color: danger ? p.red : p.ink,
                            fontWeight: FontWeight.w600)),
                    if (subtitle != null)
                      Text(subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 12)),
                  ],
                ),
              ),
              trailing ?? Icon(Icons.chevron_right, color: p.muted, size: 20),
            ],
          ),
        ),
      );
    }

    Widget group(String title, List<Widget> rows) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProfSectionTitle(title: title),
            Container(
              decoration: p.card(),
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: p.line),
                    rows[i],
                  ],
                ],
              ),
            ),
          ],
        );

    return Scaffold(
      backgroundColor: p.bg,
      bottomNavigationBar: const ProfBottomNav(current: ProfTab.plus),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _appBar(context, ref, isAr ? 'المزيد' : 'Plus'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: p.card(),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 27,
                        backgroundColor: p.petrolSoft,
                        child: Text(profInitials(name),
                            style: TextStyle(
                                color: p.petrol,
                                fontSize: 17,
                                fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: p.ink,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700)),
                            Text(
                              [
                                if (department.isNotEmpty) department,
                                profile?.email ?? '',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.muted, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      ProfTag(
                          label: isAr ? 'أستاذ' : 'Professeur',
                          bg: p.brassSoft,
                          fg: p.brass),
                    ],
                  ),
                ),
                group(isAr ? 'التدريس' : 'Enseignement', [
                  row(
                    icon: Icons.groups_outlined,
                    label: isAr ? 'أقسامي' : 'Mes classes',
                    subtitle: isAr
                        ? '${data.classes.length} قسم · ${data.studentTotal} طالب'
                        : '${data.classes.length} classes · ${data.studentTotal} étudiants',
                    onTap: () => context.go('/classes'),
                  ),
                  row(
                    icon: Icons.assignment_outlined,
                    label: isAr ? 'الواجبات وDS' : 'Devoirs et DS',
                    subtitle: isAr
                        ? 'الـ DS والامتحانات الجايين'
                        : 'DS et examens à venir',
                    onTap: () => context.go('/timetable?tab=devoirs'),
                  ),
                  row(
                    icon: Icons.campaign_outlined,
                    label: isAr ? 'انشر إعلان' : 'Publier une annonce',
                    subtitle:
                        isAr ? 'لأقسامك برك' : 'Pour tes classes uniquement',
                    onTap: () => showProfAnnouncementSheet(context),
                  ),
                  row(
                    icon: Icons.bar_chart_outlined,
                    label: isAr ? 'إدخال النتائج' : 'Saisie des notes',
                    subtitle: isAr
                        ? 'TP · DS · امتحان، والنشر للطلبة'
                        : 'TP · DS · Examen, publication aux étudiants',
                    onTap: () => context.push('/professeur/notes'),
                  ),
                ]),
                group(isAr ? 'التركيز' : 'Concentration', [
                  row(
                    icon: Icons.timer_outlined,
                    label: 'Focus · Pomodoro',
                    subtitle: isAr
                        ? 'تحضير، تصحيح، بحث، قراءة'
                        : 'Préparation, correction, recherche, lecture',
                    onTap: () => context.push('/pomodoro'),
                  ),
                  row(
                    icon: Icons.music_note_outlined,
                    label: isAr ? 'الموسيقى' : 'Musique',
                    subtitle: isAr
                        ? 'المحلية، الأجواء وYouTube'
                        : 'Locale, ambiances et YouTube',
                    onTap: () => context.push('/pomodoro?tab=musique'),
                  ),
                ]),
                group('Campus', [
                  row(
                    icon: Icons.people_outline,
                    label: isAr ? 'النوادي' : 'Clubs',
                    subtitle: memberClubs > 0
                        ? (isAr
                            ? 'عضو في $memberClubs نادي'
                            : 'Membre de $memberClubs club${memberClubs > 1 ? 's' : ''}')
                        : (isAr ? 'اكتشف نوادي الكلية' : 'Découvrir les clubs'),
                    onTap: () => context.push('/clubs'),
                  ),
                  row(
                    icon: Icons.notifications_outlined,
                    label: isAr ? 'الإشعارات' : 'Notifications',
                    subtitle: unread > 0
                        ? (isAr ? '$unread ما تقراوش' : '$unread non lues')
                        : (isAr ? 'ما فماش جديد' : 'Rien de nouveau'),
                    trailing: unread > 0
                        ? ProfTag(label: '$unread', bg: p.redSoft, fg: p.red)
                        : null,
                    onTap: () => context.push('/notifications'),
                  ),
                ]),
                group(isAr ? 'الحساب' : 'Compte', [
                  row(
                    icon: Icons.settings_outlined,
                    label: isAr ? 'الإعدادات' : 'Paramètres',
                    onTap: () => context.push('/settings'),
                  ),
                  row(
                    icon: Icons.language_outlined,
                    label: isAr ? 'اللغة' : 'Langue',
                    subtitle: isAr ? 'العربية' : 'Français',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (code, label) in [
                          ('fr', 'FR'),
                          ('ar', 'عربي'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: InkWell(
                              onTap: () => ref
                                  .read(authProvider.notifier)
                                  .setLanguage(code),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 6),
                                decoration: BoxDecoration(
                                  color: (isAr ? 'ar' : 'fr') == code
                                      ? p.petrolSoft
                                      : p.panel2,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: p.line),
                                ),
                                child: Text(label,
                                    style: TextStyle(
                                        color: (isAr ? 'ar' : 'fr') == code
                                            ? p.petrol
                                            : p.muted,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  row(
                    icon: isDark
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    label: isAr ? 'المظهر' : 'Thème',
                    subtitle: switch (themeMode) {
                      ThemeMode.light => isAr ? 'فاتح' : 'Clair',
                      ThemeMode.dark => isAr ? 'داكن' : 'Sombre',
                      ThemeMode.system => isAr ? 'حسب النظام' : 'Système',
                    },
                    trailing: Switch(
                      value: isDark,
                      activeThumbColor: p.petrol,
                      onChanged: (dark) => ref
                          .read(themeModeProvider.notifier)
                          .set(dark ? ThemeMode.dark : ThemeMode.light),
                    ),
                  ),
                  row(
                    icon: Icons.help_outline,
                    label: isAr ? 'المساعدة' : 'Aide',
                    subtitle: isAr
                        ? 'كيفاش تستعمل فضاء الأستاذ'
                        : "Utiliser l'espace professeur",
                    onTap: () => _showHelp(context, isAr),
                  ),
                  row(
                    icon: Icons.logout_outlined,
                    label: isAr ? 'تسجيل الخروج' : 'Se déconnecter',
                    danger: true,
                    onTap: () => _confirmLogout(context, ref, isAr),
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showHelp(BuildContext context, bool isAr) {
    final p = ProfPalette.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: p.panel,
        title: Text(isAr ? 'فضاء الأستاذ' : 'Espace professeur',
            style: TextStyle(color: p.ink, fontSize: 16)),
        content: Text(
          isAr
              ? '• دروسي: ارفع PDF وانشره لأقسامك ولا خلّيه مسودّة.\n'
                  '• الأقسام: علّم الحضور يدوياً ولا افتح QR الحصة.\n'
                  '• الجدول: ألغي ولا رجّع حصة، وشوف الـ DS والامتحانات.\n'
                  '• المزيد: إعلان لأقسامك، إدخال النتائج، Focus والموسيقى.'
              : '• Mes cours : envoie un PDF, publie-le pour tes classes ou garde-le en brouillon.\n'
                  '• Classes : marque la présence ou ouvre le QR de la séance.\n'
                  '• Emploi : annule ou rétablis une séance, vois les DS et examens.\n'
                  '• Plus : annonce à tes classes, saisie des notes, Focus et musique.',
          style: TextStyle(color: p.muted, height: 1.55),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: p.petrol,
                foregroundColor:
                    p.isDark ? const Color(0xFF0E2230) : Colors.white),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isAr ? 'فهمت' : 'Compris'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(
      BuildContext context, WidgetRef ref, bool isAr) async {
    final p = ProfPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: p.panel,
        title: Text(isAr ? 'تسجيل الخروج؟' : 'Se déconnecter ?',
            style: TextStyle(color: p.ink, fontSize: 16)),
        content: Text(
            isAr
                ? 'البيانات المحلية تتفسّخ من التليفون هذا.'
                : 'Les données locales seront effacées de ce téléphone.',
            style: TextStyle(color: p.muted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler',
                style: TextStyle(color: p.muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: p.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'اخرج' : 'Se déconnecter'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authProvider.notifier).signOut();
    }
  }
}

/// Presence count of a finished session today (lazy: one sheet fetch,
/// only for sessions already over).
class _ClosedPresenceTag extends ConsumerStatefulWidget {
  const _ClosedPresenceTag({required this.entry, required this.isAr});
  final TimetableEntry entry;
  final bool isAr;
  @override
  ConsumerState<_ClosedPresenceTag> createState() => _ClosedPresenceTagState();
}

class _ClosedPresenceTagState extends ConsumerState<_ClosedPresenceTag> {
  int? _present;
  int? _total;

  @override
  void initState() {
    super.initState();
    ref
        .read(profDataProvider.notifier)
        .loadSheet(widget.entry.id, profDateKey(DateTime.now()))
        .then((sheet) {
      if (mounted && sheet != null) {
        setState(() {
          _present = sheet.present;
          _total = sheet.students.length;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    if (_present == null) {
      return ProfTag(
          label: widget.isAr ? 'كملت' : 'Terminée', bg: p.panel2, fg: p.muted);
    }
    return ProfTag(
      label: widget.isAr
          ? 'الحضور $_present/$_total'
          : 'Présence $_present/$_total',
      bg: p.greenSoft,
      fg: p.green,
      icon: Icons.fact_check_outlined,
    );
  }
}
