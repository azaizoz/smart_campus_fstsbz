import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_provider.dart';
import 'exams_provider.dart';
import '../../core/widgets/load_error_view.dart';

class ExamsScreen extends ConsumerWidget {
  const ExamsScreen({super.key});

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

  int _daysLeft(String dateStr) {
    final parsed = DateTime.tryParse(dateStr);
    if (parsed == null) return -1;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final examDay = DateTime(parsed.year, parsed.month, parsed.day);
    return examDay.difference(today).inDays;
  }

  String _countdownLabel(int daysLeft, bool isAr) {
    if (daysLeft == 0) return isAr ? 'اليوم' : "Aujourd'hui";
    if (daysLeft == 1) return isAr ? 'غدا' : 'Demain';
    if (daysLeft > 1) return isAr ? 'بعد $daysLeft أيام' : 'Dans $daysLeft jours';
    return isAr ? 'انتهى' : 'Terminé';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(examsProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final role = ref.watch(authProvider).profile?.role;
    final upcoming = state.exams.where((e) => _daysLeft(e.date) >= 0).toList()
      ..sort((a, b) => a.date.compareTo(b.date) != 0
          ? a.date.compareTo(b.date)
          : a.startMinute - b.startMinute);

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الامتحانات' : 'Examens'),
        actions: [
          if (role == 'student')
            TextButton.icon(
              onPressed: () => context.push('/reminders'),
              icon: const Icon(Icons.alarm_outlined, color: Colors.white),
              label: Text(
                isAr ? 'تذكيراتي' : 'Mes rappels',
                style: const TextStyle(color: Colors.white),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(examsProvider.notifier).loadExams(),
        child: Builder(
          builder: (context) {
            if (state.loading && state.exams.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.error != null && state.exams.isEmpty) {
              return LoadErrorView(
                onRetry: () => ref.read(examsProvider.notifier).loadExams(),
              );
            }
            if (upcoming.isEmpty) {
              return Center(
                child: Text(
                  isAr ? 'لا توجد امتحانات قادمة' : 'Aucun examen à venir',
                  textAlign: TextAlign.center,
                ),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: upcoming.length,
              itemBuilder: (context, index) {
                final ex = upcoming[index];
                final daysLeft = _daysLeft(ex.date);
                final reminded = state.remindedIds.contains(ex.id);
                final badgeColor = daysLeft == 0
                    ? Colors.red
                    : daysLeft == 1
                        ? Colors.amber.shade800
                        : Colors.indigo;
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _countdownLabel(daysLeft, isAr),
                                style: TextStyle(fontSize: 11, color: badgeColor, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              ex.date,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isAr ? ex.courseTitleAr : ex.courseTitleFr,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text('${ex.courseCode} · ${ex.groupId}'),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(ex.roomLabel),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text('${ex.start}–${ex.end}'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isAr ? ex.professorNameAr : ex.professorNameFr,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (ex.dayOfWeek >= 1 && ex.dayOfWeek <= 7) ...[
                          const SizedBox(height: 4),
                          Text(
                            _dayName(ex.dayOfWeek, isAr),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        if (role == 'student') ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: reminded
                                ? OutlinedButton.icon(
                                    onPressed: null,
                                    icon: const Icon(Icons.check),
                                    label: Text(isAr ? 'تمت إضافة التذكير' : 'Rappel ajouté'),
                                  )
                                : FilledButton.icon(
                                    onPressed: () async {
                                      final err = await ref.read(examsProvider.notifier).createReminder(ex);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(err ??
                                              (isAr
                                                  ? 'تمت إضافة التذكير ليوم الامتحان'
                                                  : 'Rappel ajouté pour le jour de l’examen')),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.alarm_add),
                                    label: Text(isAr ? 'زيد تذكير' : 'Ajouter un rappel'),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
