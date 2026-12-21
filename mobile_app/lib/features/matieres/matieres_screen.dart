import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/responsive.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/app_animations.dart';
import '../auth/auth_provider.dart';
import '../grades/grades_provider.dart';
import '../timetable/timetable_provider.dart';
import 'matieres_provider.dart';

/// Mes notes, redesigned to the validated mockup (2026-12-16):
/// title + semester/group subtitle, teal « Moyenne générale » card
/// with mention chip, then « Par matière » rows with the subject
/// average on the right. Tap a row for the detail breakdown.
class MatieresScreen extends ConsumerWidget {
  const MatieresScreen({super.key});

  String _fmt(double? v) => v == null ? '—' : v.toStringAsFixed(2);

  Future<void> _reload(WidgetRef ref) async {
    await Future.wait([
      ref.read(gradesProvider.notifier).loadGrades(),
      ref.read(timetableProvider.notifier).loadTimetable(),
    ]);
  }

  String? _mention(double? avg, bool isAr) {
    if (avg == null) return null;
    if (avg >= 16) return isAr ? 'تقدير ممتاز' : 'Mention Très Bien';
    if (avg >= 14) return isAr ? 'تقدير جيد جداً' : 'Mention Bien';
    if (avg >= 12) return isAr ? 'تقدير جيد' : 'Mention Assez Bien';
    if (avg >= 10) return isAr ? 'مقبول' : 'Mention Passable';
    return isAr ? 'دون المعدل' : 'En dessous de la moyenne';
  }

  String _components(Matiere m, bool isAr) {
    final parts = <String>[];
    if (m.grades.any((g) => g.tp != null)) parts.add('TP');
    if (m.grades.any((g) => g.ds != null)) parts.add('DS');
    if (m.grades.any((g) => g.examen != null)) {
      parts.add(isAr ? 'امتحان' : 'Examen');
    }
    if (parts.isEmpty) {
      return isAr ? 'ما فماش نتائج بعد' : 'Pas encore de notes';
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matieres = ref.watch(matieresProvider);
    final generalAverage = ref.watch(matieresGeneralAverageProvider);
    final gradesState = ref.watch(gradesProvider);
    final ttState = ref.watch(timetableProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final month = DateTime.now().month;
    final semester = (month >= 9 || month == 1) ? 1 : 2;
    final mention = _mention(generalAverage, isAr);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _reload(ref),
          child: Builder(
            builder: (context) {
              final loading =
                  (gradesState.loading || ttState.loading) && matieres.isEmpty;
              if (loading) {
                return const ShimmerList(count: 4, height: 96);
              }
              if (matieres.isEmpty &&
                  gradesState.error != null &&
                  ttState.error != null) {
                return LoadErrorView(onRetry: () => _reload(ref));
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  Text(
                    isAr ? 'نتائجي' : 'Mes notes',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      isAr ? 'السداسي $semester' : 'Semestre $semester',
                      if (profile?.groupCode != null)
                        profile!.groupCode!.replaceAll('-', ' · '),
                    ].join(' — '),
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 14),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.teal,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.lime,
                          offset: Offset(5, 5),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Stack(
                        children: [
                          Positioned(
                            top: -14,
                            right: -14,
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: AppColors.pink,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAr ? 'المعدل العام' : 'MOYENNE GÉNÉRALE',
                                  style: const TextStyle(
                                    color: AppColors.cream,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    if (generalAverage != null)
                                      TickerNumber(
                                        value: generalAverage,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 46,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )
                                    else
                                      Text(
                                        _fmt(generalAverage),
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 46,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    const SizedBox(width: 6),
                                    const Text(
                                      '/ 20',
                                      textDirection: TextDirection.ltr,
                                      style: TextStyle(
                                        color: AppColors.cream,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                if (mention != null) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 7),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                          color: AppColors.lime, width: 1.5),
                                    ),
                                    child: Text(
                                      mention,
                                      style: const TextStyle(
                                        color: AppColors.lime,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    isAr ? 'حسب المادة' : 'Par matière',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (matieres.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text(
                          isAr
                              ? 'لا توجد مواد بعد'
                              : 'Aucune matière pour le moment',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    )
                  else
                    ResponsiveCards(children: [
                      for (final (i, m) in matieres.indexed)
                        FadeSlideIn(
                          index: i,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 14),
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
                            child: InkWell(
                              onTap: () =>
                                  context.push('/matieres/${m.courseId}'),
                              borderRadius: BorderRadius.circular(24),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(18, 16, 18, 16),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (isAr ? m.titleAr : m.titleFr)
                                                    .isNotEmpty
                                                ? (isAr ? m.titleAr : m.titleFr)
                                                : m.titleFr,
                                            style: TextStyle(
                                              color: textColor,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            _components(m, isAr),
                                            style: const TextStyle(
                                              color: AppColors.muted,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Row(
                                            children: [
                                              const Icon(Icons.person_outline,
                                                  size: 15,
                                                  color: AppColors.muted),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  isAr &&
                                                          m.professorAr
                                                              .isNotEmpty
                                                      ? m.professorAr
                                                      : m.professorFr,
                                                  style: const TextStyle(
                                                    color: AppColors.muted,
                                                    fontSize: 13,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      _fmt(m.average),
                                      textDirection: TextDirection.ltr,
                                      style: TextStyle(
                                        color: m.average == null
                                            ? AppColors.muted
                                            : textColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
