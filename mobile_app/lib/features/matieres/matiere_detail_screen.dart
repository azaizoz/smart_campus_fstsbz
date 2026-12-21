import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/contracts/models.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../../core/widgets/app_animations.dart';
import '../auth/auth_provider.dart';
import '../cours/cours_section.dart';
import 'matieres_provider.dart';

Color _averageColor(double? avg) {
  if (avg == null) return Colors.grey;
  if (avg < 10) return Colors.red;
  if (avg < 12) return Colors.orange;
  return Colors.green;
}

class MatiereDetailScreen extends ConsumerWidget {
  const MatiereDetailScreen({super.key, required this.courseId});

  final String courseId;

  String _fmt(double? v) =>
      v == null ? '—' : v.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    Matiere? matiere;
    for (final m in ref.watch(matieresProvider)) {
      if (m.courseId == courseId) matiere = m;
    }

    if (matiere == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(isAr ? 'المادة' : 'Matière'),
        ),
        bottomNavigationBar: const AppBottomNav(current: AppTab.grades),
        body: Center(
          child: Text(isAr ? 'المادة غير موجودة' : 'Matière introuvable'),
        ),
      );
    }

    final m = matiere;
    final title = (isAr ? m.titleAr : m.titleFr).isNotEmpty
        ? (isAr ? m.titleAr : m.titleFr)
        : m.titleFr;
    final prof = (isAr ? m.professorAr : m.professorFr).isNotEmpty
        ? (isAr ? m.professorAr : m.professorFr)
        : m.professorFr;
    final avg = m.average;
    final multi = m.grades.length > 1;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
      ),
      bottomNavigationBar: const AppBottomNav(current: AppTab.grades),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  prof.isNotEmpty ? '${m.courseCode} · $prof' : m.courseCode,
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isAr ? 'معدل المادة' : 'Moyenne de la matière',
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    Text(
                      avg != null ? '${_fmt(avg)}/20' : '—',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                        color: _averageColor(avg),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (m.grades.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Center(
                child: Text(
                  isAr
                      ? 'لا توجد نتائج منشورة بعد لهذه المادة'
                      : 'Aucune note publiée pour cette matière',
                ),
              ),
            ),
          ...m.grades.map((g) => _gradeCard(context, g, isAr, multi)),
          if (m.grades.length == 1) _formulaCard(context, m.grades.first, isAr),
          CoursSection(courseId: m.courseId, courseTitle: title),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => context.go('/timetable'),
            icon: const Icon(Icons.calendar_month),
            label: Text(isAr ? 'شوف الجدول' : "Voir l'emploi"),
          ),
        ],
      ),
    );
  }

  Widget _gradeCard(
      BuildContext context, Grade g, bool isAr, bool showStudent) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showStudent)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  g.studentFullNameFr,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            _componentRow(
              context,
              label: 'TP',
              weight: '20%',
              value: g.tp,
              isAr: isAr,
            ),
            _componentRow(
              context,
              label: 'DS',
              weight: '30%',
              value: g.ds,
              isAr: isAr,
            ),
            _componentRow(
              context,
              label: isAr ? 'الامتحان' : 'Examen',
              weight: '50%',
              value: g.examen,
              isAr: isAr,
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? 'المعدل' : 'Moyenne',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  g.average != null ? '${_fmt(g.average)}/20' : '—',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: _averageColor(g.average),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _componentRow(
    BuildContext context, {
    required String label,
    required String weight,
    required double? value,
    required bool isAr,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 80,
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
          Text(
            '($weight)',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          Text(
            value != null
                ? '${_fmt(value)}/20'
                : (isAr ? 'في الانتظار' : 'En attente'),
            style: TextStyle(
              fontWeight: value != null ? FontWeight.bold : FontWeight.normal,
              color: value != null
                  ? null
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// Shows how the average is computed, with re-weighting when a
  /// component is missing (same rule as the backend).
  Widget _formulaCard(BuildContext context, Grade g, bool isAr) {
    final parts = <String>[];
    if (g.tp != null) parts.add('TP (20%) × ${_fmt(g.tp)}');
    if (g.ds != null) parts.add('DS (30%) × ${_fmt(g.ds)}');
    if (g.examen != null) {
      parts.add('${isAr ? 'الامتحان' : 'Examen'} (50%) × ${_fmt(g.examen)}');
    }
    final missing = (g.tp == null ? 1 : 0) +
        (g.ds == null ? 1 : 0) +
        (g.examen == null ? 1 : 0);
    var expanded = true;
    return StatefulBuilder(
      builder: (context, setState) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => expanded = !expanded),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isAr
                          ? 'كيفاش تحسب المعدل'
                          : 'Comment la moyenne est calculée',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 280),
                    child: const Icon(Icons.expand_more, size: 20),
                  ),
                ],
              ),
            ),
            AnimatedExpand(
              expanded: expanded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  Text(
                    parts.isEmpty
                        ? (isAr
                            ? 'لا توجد نتائج بعد'
                            : 'Aucune note pour le moment')
                        : '${parts.join(' + ')} = ${_fmt(g.average)}/20',
                  ),
                  if (missing > 0 && parts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        isAr
                            ? 'المعدل محسوب من العناصر الموجودة فقط (إعادة توزيع الأوزان)'
                            : 'Moyenne calculée sur les composantes disponibles '
                                '(re-pondération)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
