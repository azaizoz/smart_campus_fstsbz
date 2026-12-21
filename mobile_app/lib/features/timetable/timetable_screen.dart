import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/contracts/models.dart';
import '../../core/responsive.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/load_error_view.dart';
import '../attendance/presence_provider.dart';
import '../auth/auth_provider.dart';
import 'timetable_provider.dart';

/// Emploi du temps, redesigned to the validated mockup (2026-12-16):
/// title + group/week subtitle + academic-year chip, day selector
/// (Lun–Sam with dates), timeline rows with time column and session
/// cards (type chip, « Maintenant » marker, « Annulé » state).
class TimetableScreen extends ConsumerStatefulWidget {
  const TimetableScreen({super.key, this.initialDay});

  /// Weekday to open on (1=Mon..6=Sat), e.g. from a cancellation
  /// notification. Null = today.
  final int? initialDay;

  @override
  ConsumerState<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends ConsumerState<TimetableScreen> {
  // Selected weekday (1 = Monday … 6 = Saturday). Sunday shows Monday.
  late int _selectedDay;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now().weekday;
    final wanted = widget.initialDay;
    _selectedDay = (wanted != null && wanted >= 1 && wanted <= 6)
        ? wanted
        : (today > 6 ? 1 : today);
  }

  DateTime get _monday {
    final now = DateTime.now();
    final base = DateTime(now.year, now.month, now.day);
    return base.subtract(Duration(days: now.weekday - 1));
  }

  DateTime _dateForDay(int day) => _monday.add(Duration(days: day - 1));

  String _dateStr(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  String _timeLabel(int minute) {
    final h = (minute ~/ 60).toString().padLeft(2, '0');
    final m = (minute % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  String get _academicYear {
    final now = DateTime.now();
    final start = now.month >= 9 ? now.year : now.year - 1;
    return '$start/${start + 1}';
  }

  String _typeLabel(String type, bool isAr) {
    switch (type.toUpperCase()) {
      case 'CI':
      case 'CM':
      case 'COURS':
        return isAr ? 'درس' : 'Cours';
      default:
        return type.toUpperCase();
    }
  }

  Color _barColor(String type) {
    switch (type.toUpperCase()) {
      case 'TD':
        return AppColors.lime;
      case 'TP':
        return AppColors.pink;
      default:
        return AppColors.teal;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(timetableProvider);
    final presence = ref.watch(presenceProvider).presence;
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final role = profile?.role;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final now = DateTime.now();
    final nowMinute = now.hour * 60 + now.minute;
    final selectedDate = _dateForDay(_selectedDay);
    final selectedDateStr = _dateStr(selectedDate);
    final isToday = _selectedDay == now.weekday;

    final dayEntries = state.entries
        .where((e) => e.dayOfWeek == _selectedDay)
        .toList()
      ..sort((a, b) => a.startMinute.compareTo(b.startMinute));

    const dayShortFr = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam'];
    const dayShortAr = ['إثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];

    Widget typeChip(TimetableEntry entry) {
      final type = entry.sessionType.toUpperCase();
      Color bg;
      Color fg;
      switch (type) {
        case 'TD':
          bg = AppColors.lime;
          fg = AppColors.ink;
        case 'TP':
          bg = AppColors.yellow;
          fg = AppColors.ink;
        default:
          bg = isDark ? const Color(0xFF173F52) : const Color(0xFFD9EAF5);
          fg = isDark ? AppColors.lime : AppColors.teal;
      }
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          _typeLabel(entry.sessionType, isAr),
          style:
              TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 12),
        ),
      );
    }

    Widget sessionRow(TimetableEntry entry, {int? day, bool compact = false}) {
      final dateStr =
          day == null ? selectedDateStr : _dateStr(_dateForDay(day));
      final todayFlag = day == null ? isToday : day == now.weekday;
      ClassCancellation? cancelled;
      for (final c in state.cancellations) {
        if (c.timetableEntryId == entry.id && c.occurrenceDate == dateStr) {
          cancelled = c;
          break;
        }
      }
      final isCancelled = cancelled != null;
      final isNow = todayFlag &&
          !isCancelled &&
          nowMinute >= entry.startMinute &&
          nowMinute < entry.endMinute;

      // Point vert: recorded status for this occurrence, else grey
      // « À venir » while the session is still ahead. Cancelled
      // sessions and past unrecorded sessions show no dot.
      String? presenceStatus;
      if (role == 'student' && !isCancelled) {
        presenceStatus = presence.statusFor(entry.id, dateStr);
        final todayStr = _dateStr(DateTime(now.year, now.month, now.day));
        final stillAhead = dateStr.compareTo(todayStr) > 0 ||
            (todayFlag && nowMinute < entry.endMinute);
        if (presenceStatus == null && stillAhead) {
          presenceStatus = 'upcoming';
        }
      }

      return Padding(
        padding: EdgeInsets.only(bottom: compact ? 10 : 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact)
                SizedBox(
                  width: 52,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 14),
                      Text(
                        _timeLabel(entry.startMinute),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _timeLabel(entry.endMinute),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              if (!compact) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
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
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: 4,
                        margin: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: _barColor(entry.sessionType),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  typeChip(entry),
                                  if (isNow) ...[
                                    const SizedBox(width: 10),
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF65A30D),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      isAr ? 'الآن' : 'Maintenant',
                                      style: TextStyle(
                                        color: isDark
                                            ? AppColors.lime
                                            : const Color(0xFF65A30D),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                  if (presenceStatus != null) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: presenceStatus == 'present'
                                            ? (isDark
                                                ? AppColors.lime
                                                : const Color(0xFF65A30D))
                                            : presenceStatus == 'absent'
                                                ? AppColors.pink
                                                : AppColors.muted,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      presenceStatus == 'present'
                                          ? (isAr ? 'حاضر' : 'Présent')
                                          : presenceStatus == 'absent'
                                              ? (isAr ? 'غايب' : 'Absent')
                                              : (isAr ? 'قادمة' : 'À venir'),
                                      style: TextStyle(
                                        color: presenceStatus == 'present'
                                            ? (isDark
                                                ? AppColors.lime
                                                : const Color(0xFF65A30D))
                                            : presenceStatus == 'absent'
                                                ? AppColors.pink
                                                : AppColors.muted,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                  if (isCancelled) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF4A2438)
                                            : const Color(0xFFF9DCEB),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        isAr ? 'ملغاة' : 'Annulé',
                                        style: TextStyle(
                                          color: isDark
                                              ? AppColors.pink
                                              : const Color(0xFFB83A75),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (compact) ...[
                                Text(
                                  '${_timeLabel(entry.startMinute)} – ${_timeLabel(entry.endMinute)}',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                      color: textColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                                const SizedBox(height: 4),
                              ],
                              Text(
                                isAr
                                    ? entry.courseTitleAr
                                    : entry.courseTitleFr,
                                style: TextStyle(
                                  color:
                                      isCancelled ? AppColors.muted : textColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: compact ? 15 : 18,
                                  decoration: isCancelled
                                      ? TextDecoration.lineThrough
                                      : null,
                                  decorationColor: AppColors.muted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(Icons.location_on_outlined,
                                      size: 16, color: AppColors.muted),
                                  const SizedBox(width: 4),
                                  Text(
                                    entry.roomLabel,
                                    style: const TextStyle(
                                        color: AppColors.muted, fontSize: 13),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.person_outline,
                                      size: 16, color: AppColors.muted),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      isAr && entry.professorNameAr.isNotEmpty
                                          ? entry.professorNameAr
                                          : entry.professorNameFr,
                                      style: const TextStyle(
                                          color: AppColors.muted, fontSize: 13),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              if (isCancelled &&
                                  cancelled.reason.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  cancelled.reason,
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12),
                                ),
                              ],
                              if (role == 'professor') ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: isCancelled && todayFlag
                                        ? null
                                        : () => context.push(
                                            '/attendance/generate',
                                            extra: entry),
                                    icon: const Icon(Icons.qr_code_2),
                                    label: Text(
                                      isCancelled && todayFlag
                                          ? (isAr
                                              ? 'الحصة ملغاة اليوم'
                                              : 'Séance annulée aujourd’hui')
                                          : (isAr
                                              ? 'إنشاء رمز QR للحضور'
                                              : 'Générer le QR de présence'),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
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

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(timetableProvider.notifier).loadTimetable();
            await ref.read(presenceProvider.notifier).loadPresence();
          },
          child: Builder(
            builder: (context) {
              if (state.loading && state.entries.isEmpty) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state.error != null && state.entries.isEmpty) {
                return LoadErrorView(
                  onRetry: () =>
                      ref.read(timetableProvider.notifier).loadTimetable(),
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr ? 'جدول الحصص' : 'Emploi du temps',
                              style: TextStyle(
                                color: textColor,
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (profile?.groupCode != null)
                                  profile!.groupCode!.replaceAll('-', ' · '),
                                isAr ? 'الأسبوع الحالي' : 'Semaine en cours',
                              ].join(' — '),
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF173F52)
                              : const Color(0xFFD9EAF5),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _academicYear,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: isDark ? AppColors.lime : AppColors.teal,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (!isWideWidth(constraints.maxWidth)) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                for (var day = 1; day <= 6; day++) ...[
                                  if (day > 1) const SizedBox(width: 8),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () =>
                                          setState(() => _selectedDay = day),
                                      borderRadius: BorderRadius.circular(16),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 10),
                                        decoration: BoxDecoration(
                                          color: day == _selectedDay
                                              ? AppColors.teal
                                              : cardColor,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                            color:
                                                day == _selectedDay && !isDark
                                                    ? AppColors.ink
                                                    : borderColor,
                                            width:
                                                day == _selectedDay && !isDark
                                                    ? 1.5
                                                    : 1,
                                          ),
                                          boxShadow:
                                              day == _selectedDay && !isDark
                                                  ? const [
                                                      BoxShadow(
                                                        color: AppColors.ink,
                                                        offset: Offset(3, 3),
                                                      ),
                                                    ]
                                                  : null,
                                        ),
                                        child: Column(
                                          children: [
                                            Text(
                                              isAr
                                                  ? dayShortAr[day - 1]
                                                  : dayShortFr[day - 1],
                                              style: TextStyle(
                                                color: day == _selectedDay
                                                    ? AppColors.cream
                                                    : AppColors.muted,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _dateForDay(day)
                                                  .day
                                                  .toString()
                                                  .padLeft(2, '0'),
                                              style: TextStyle(
                                                color: day == _selectedDay
                                                    ? AppColors.cream
                                                    : textColor,
                                                fontSize: 17,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 22),
                            if (dayEntries.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: Text(
                                    isAr
                                        ? 'ما فماش حصص في النهار هذا'
                                        : 'Aucune séance ce jour',
                                    style:
                                        const TextStyle(color: AppColors.muted),
                                  ),
                                ),
                              )
                            else
                              for (final entry in dayEntries) sessionRow(entry),
                          ],
                        );
                      }
                      // Wide desktop: the whole week side by side,
                      // one column per day (Lun-Sam), today highlighted.
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var day = 1; day <= 6; day++) ...[
                            if (day > 1) const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  InkWell(
                                    onTap: () =>
                                        setState(() => _selectedDay = day),
                                    borderRadius: BorderRadius.circular(16),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: day == now.weekday
                                            ? AppColors.teal
                                            : cardColor,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                            color: day == now.weekday && !isDark
                                                ? AppColors.ink
                                                : borderColor),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            isAr
                                                ? dayShortAr[day - 1]
                                                : dayShortFr[day - 1],
                                            style: TextStyle(
                                              color: day == now.weekday
                                                  ? AppColors.cream
                                                  : AppColors.muted,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _dateForDay(day)
                                                .day
                                                .toString()
                                                .padLeft(2, '0'),
                                            style: TextStyle(
                                              color: day == now.weekday
                                                  ? AppColors.cream
                                                  : textColor,
                                              fontSize: 17,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Builder(builder: (context) {
                                    final entries = state.entries
                                        .where((e) => e.dayOfWeek == day)
                                        .toList()
                                      ..sort((a, b) => a.startMinute
                                          .compareTo(b.startMinute));
                                    if (entries.isEmpty) {
                                      return const Padding(
                                        padding:
                                            EdgeInsets.symmetric(vertical: 24),
                                        child: Center(
                                          child: Text('—',
                                              style: TextStyle(
                                                  color: AppColors.muted)),
                                        ),
                                      );
                                    }
                                    return Column(
                                      children: [
                                        for (final entry in entries)
                                          sessionRow(entry,
                                              day: day, compact: true),
                                      ],
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
