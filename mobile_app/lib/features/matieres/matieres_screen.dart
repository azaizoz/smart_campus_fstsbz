import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/app_bottom_nav.dart';
import '../../core/widgets/load_error_view.dart';
import '../auth/auth_provider.dart';
import '../grades/grades_provider.dart';
import '../timetable/timetable_provider.dart';
import 'matieres_provider.dart';

Color _averageColor(double? avg) {
  if (avg == null) return Colors.grey;
  if (avg < 10) return Colors.red;
  if (avg < 12) return Colors.orange;
  return Colors.green;
}

class MatieresScreen extends ConsumerWidget {
  const MatieresScreen({super.key});

  String _fmt(double? v) =>
      v == null ? '—' : v.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');

  Future<void> _reload(WidgetRef ref) async {
    await Future.wait([
      ref.read(gradesProvider.notifier).loadGrades(),
      ref.read(timetableProvider.notifier).loadTimetable(),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matieres = ref.watch(matieresProvider);
    final generalAverage = ref.watch(matieresGeneralAverageProvider);
    final gradesState = ref.watch(gradesProvider);
    final ttState = ref.watch(timetableProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final filter = ref.watch(matieresFilterProvider);
    final scheme = Theme.of(context).colorScheme;

    List<Matiere> visible = matieres;
    if (filter == 1) {
      visible = matieres.where((m) => m.hasGrades).toList();
    } else if (filter == 2) {
      visible = matieres.where((m) => !m.hasGrades).toList();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'المواد الدراسية' : 'Mes matières'),
      ),
      bottomNavigationBar: const AppBottomNav(current: AppTab.grades),
      body: RefreshIndicator(
        onRefresh: () => _reload(ref),
        child: Builder(
          builder: (context) {
            final loading =
                (gradesState.loading || ttState.loading) && matieres.isEmpty;
            if (loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (matieres.isEmpty &&
                gradesState.error != null &&
                ttState.error != null) {
              return LoadErrorView(onRetry: () => _reload(ref));
            }
            if (matieres.isEmpty) {
              return Center(
                child: Text(
                  isAr ? 'لا توجد مواد بعد' : 'Aucune matière pour le moment',
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr ? 'المعدل العام' : 'Moyenne générale',
                              style: const TextStyle(fontSize: 13),
                            ),
                            Text(
                              _fmt(generalAverage),
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        isAr
                            ? '${matieres.length} مادة'
                            : '${matieres.length} matières',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    _filterChip(
                      context,
                      label: isAr ? 'الكل' : 'Toutes',
                      selected: filter == 0,
                      onSelected: () => ref
                          .read(matieresFilterProvider.notifier)
                          .state = 0,
                    ),
                    const SizedBox(width: 8),
                    _filterChip(
                      context,
                      label: isAr ? 'مع نتائج' : 'Avec notes',
                      selected: filter == 1,
                      onSelected: () => ref
                          .read(matieresFilterProvider.notifier)
                          .state = 1,
                    ),
                    const SizedBox(width: 8),
                    _filterChip(
                      context,
                      label: isAr ? 'بدون نتائج' : 'Sans notes',
                      selected: filter == 2,
                      onSelected: () => ref
                          .read(matieresFilterProvider.notifier)
                          .state = 2,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...visible.map((m) => _matiereCard(context, ref, m, isAr)),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Center(
                      child: Text(
                        isAr
                            ? 'لا توجد مواد في هذا التصنيف'
                            : 'Aucune matière dans cette catégorie',
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _filterChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }

  Widget _matiereCard(
      BuildContext context, WidgetRef ref, Matiere m, bool isAr) {
    final title = (isAr ? m.titleAr : m.titleFr).isNotEmpty
        ? (isAr ? m.titleAr : m.titleFr)
        : m.titleFr;
    final prof = (isAr ? m.professorAr : m.professorFr).isNotEmpty
        ? (isAr ? m.professorAr : m.professorFr)
        : m.professorFr;
    final avg = m.average;
    final color = _averageColor(avg);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => context.push('/matieres/${m.courseId}'),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    avg != null ? '${_fmt(avg)}/20' : '—',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                prof.isNotEmpty ? '${m.courseCode} · $prof' : m.courseCode,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (avg ?? 0) / 20,
                  minHeight: 8,
                  color: color,
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                m.hasGrades
                    ? (isAr
                        ? '${m.grades.length} نتيجة منشورة'
                        : '${m.grades.length} note(s) publiée(s)')
                    : (isAr
                        ? 'لا توجد نتائج منشورة بعد'
                        : 'Aucune note publiée pour le moment'),
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
