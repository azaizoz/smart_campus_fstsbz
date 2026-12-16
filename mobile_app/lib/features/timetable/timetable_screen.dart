import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/contracts/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../../l10n/app_localizations.dart';
import '../auth/auth_provider.dart';
import 'timetable_provider.dart';
import '../../core/widgets/load_error_view.dart';

class TimetableScreen extends ConsumerWidget {
  const TimetableScreen({super.key});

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

  String _nextOccurrence(int dayOfWeek) {
    final now = DateTime.now();
    final base = DateTime(now.year, now.month, now.day);
    for (var i = 0; i < 14; i++) {
      final dt = base.add(Duration(days: i));
      final js = dt.weekday;
      if (js == dayOfWeek) {
        final m = dt.month.toString().padLeft(2, '0');
        final d = dt.day.toString().padLeft(2, '0');
        return '${dt.year}-$m-$d';
      }
    }
    return _todayStr();
  }

  Color _typeColor(String type) {
    switch (type.toUpperCase()) {
      case 'TP':
        return AppColors.lime;
      case 'TD':
        return AppColors.yellow;
      case 'CI':
        return AppColors.teal;
      case 'CR':
        return AppColors.pink;
      default:
        return AppColors.teal;
    }
  }

  Color _typeOnColor(String type) {
    switch (type.toUpperCase()) {
      case 'CI':
      case 'CR':
        return Colors.white;
      default:
        return AppColors.ink;
    }
  }


  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(timetableProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final role = ref.watch(authProvider).profile?.role;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.timetableTab),
      ),
      bottomNavigationBar: const AppBottomNav(current: AppTab.timetable),
      floatingActionButton: FloatingActionButton(
        tooltip: isAr ? 'المساعد الذكي' : 'Assistant',
        onPressed: () => context.push('/chatbot'),
        child: const Icon(Icons.chat_bubble_outline),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(timetableProvider.notifier).loadTimetable(),
        child: Builder(
          builder: (context) {
            if (state.loading && state.entries.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }

            if (state.error != null && state.entries.isEmpty) {
              return LoadErrorView(
                onRetry: () => ref.read(timetableProvider.notifier).loadTimetable(),
              );
            }

            final scheme = Theme.of(context).colorScheme;
            final now = DateTime.now();
            final todayWeekday = now.weekday;
            final todayCount = state.entries.where((e) => e.dayOfWeek == todayWeekday).length;
            final days = <int>[];
            for (final e in state.entries) {
              if (!days.contains(e.dayOfWeek)) days.add(e.dayOfWeek);
            }
            days.sort();

            Widget sessionCard(dynamic entry) {
              final next = _nextOccurrence(entry.dayOfWeek);
              ClassCancellation? cancelled;
              for (final c in state.cancellations) {
                if (c.timetableEntryId == entry.id && c.occurrenceDate == next) {
                  cancelled = c;
                  break;
                }
              }
              final cancelledToday = cancelled != null && cancelled.occurrenceDate == _todayStr();
              final typeColor = _typeColor(entry.sessionType);
              final onType = _typeOnColor(entry.sessionType);
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: typeColor,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              entry.sessionType,
                              style: TextStyle(color: onType, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.courseCode,
                              style: TextStyle(fontWeight: FontWeight.bold, color: scheme.primary, fontSize: 13),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                entry.formattedTimeRange(),
                                style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isAr ? entry.courseTitleAr : entry.courseTitleFr,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.person_outline, size: 16, color: AppColors.muted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isAr ? entry.professorNameAr : entry.professorNameFr,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(Icons.meeting_room_outlined, size: 16, color: AppColors.muted),
                          const SizedBox(width: 6),
                          Text(entry.roomLabel, style: Theme.of(context).textTheme.bodyMedium),
                        ],
                      ),
                      if (cancelled != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isAr
                                ? 'ملغاة في ${cancelled.occurrenceDate}${cancelled.reason.isNotEmpty ? ' — ${cancelled.reason}' : ''}'
                                : 'Annulée le ${cancelled.occurrenceDate}${cancelled.reason.isNotEmpty ? ' — ${cancelled.reason}' : ''}',
                            style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      if (role == 'professor') ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: cancelledToday
                                ? null
                                : () => context.push('/attendance/generate', extra: entry),
                            icon: const Icon(Icons.qr_code_2),
                            label: Text(
                              cancelledToday
                                  ? (isAr ? 'الحصة ملغاة اليوم' : 'Séance annulée aujourd’hui')
                                  : (isAr ? 'إنشاء رمز QR للحضور' : 'Générer le QR de présence'),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }

            Widget dayHeader(int day) {
              final isToday = day == todayWeekday;
              return Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: isToday ? AppColors.pink : AppColors.ink,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _dayName(day, isAr),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _nextOccurrence(day),
                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                    if (isToday) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.lime,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          isAr ? 'اليوم' : "Aujourd'hui",
                          style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (state.isOfflineFallback)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.yellow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      l10n.offlineBanner,
                      style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w600),
                    ),
                  ),
                if (state.entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: Text(l10n.noSchedule)),
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.teal,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAr ? 'اليوم ${_dayName(todayWeekday, isAr)}' : "Aujourd'hui — ${_dayName(todayWeekday, isAr)}",
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isAr ? '$todayCount حصص اليوم' : "$todayCount séance(s) aujourd'hui",
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.lime,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${now.day}/${now.month}',
                            style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final day in days) ...[
                    dayHeader(day),
                    ...state.entries.where((e) => e.dayOfWeek == day).map(sessionCard),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
