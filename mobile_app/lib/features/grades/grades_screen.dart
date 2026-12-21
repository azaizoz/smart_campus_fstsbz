import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/responsive.dart';
import '../auth/auth_provider.dart';
import 'grades_provider.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/app_animations.dart';

class GradesScreen extends ConsumerWidget {
  const GradesScreen({super.key});

  String _fmt(double? v) =>
      v == null ? '—' : v.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(gradesProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final avg = state.semesterAverage;

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'النتائج' : 'Notes'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(gradesProvider.notifier).loadGrades(),
        child: Builder(
          builder: (context) {
            if (state.loading && state.grades.isEmpty) {
              return const ShimmerList(count: 4, height: 96);
            }
            if (state.error != null && state.grades.isEmpty) {
              return LoadErrorView(
                onRetry: () => ref.read(gradesProvider.notifier).loadGrades(),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (avg != null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.indigo.shade50,
                      border: Border.all(color: Colors.indigo.shade200),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isAr ? 'المعدل العام' : 'Moyenne générale',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TickerNumber(
                              value: avg,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: Colors.indigo,
                              ),
                            ),
                            const Text(
                              ' / 20',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: Colors.indigo,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (state.grades.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        isAr
                            ? 'لا توجد نتائج منشورة بعد'
                            : 'Aucune note publiée pour le moment',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ResponsiveCards(children: [
                  ...state.grades.asMap().entries.map((entry) {
                    final g = entry.value;
                    return FadeSlideIn(
                      index: entry.key,
                      child: Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${g.courseCode} · ${g.semester}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.indigo,
                                    ),
                                  ),
                                  if (!g.published)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade100,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        isAr ? 'مسودة' : 'Brouillon',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.amber.shade800),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                isAr ? g.courseTitleAr : g.courseTitleFr,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                        'TP ${g.tp ?? '—'} · DS ${g.ds ?? '—'} · Ex ${g.examen ?? '—'}'),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.indigo.shade50,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${_fmt(g.average)} / 20',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.indigo,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ]),
              ],
            );
          },
        ),
      ),
    );
  }
}
