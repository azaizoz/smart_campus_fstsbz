import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/load_error_view.dart';
import '../auth/auth_provider.dart';
import 'presence_provider.dart';

/// « Ma présence » (point vert, preview approved 2026-12-18): teal
/// summary card with the overall rate, per-matière rate bars with a
/// pink warning under 70%, and the latest sessions with green/pink
/// dots. Data: GET /attendance/mine, cached offline (silent).
class PresenceScreen extends ConsumerWidget {
  const PresenceScreen({super.key});

  String _dateLabel(String iso, bool isAr) {
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const monthsFr = [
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
      'déc.',
    ];
    const monthsAr = [
      'جانفي',
      'فيفري',
      'مارس',
      'أفريل',
      'ماي',
      'جوان',
      'جويلية',
      'أوت',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    final month = isAr ? monthsAr[d.month - 1] : monthsFr[d.month - 1];
    return '${d.day} $month ${d.year}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(presenceProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final presence = state.presence;
    const green = Color(0xFF65A30D);

    Widget dot(String status) {
      return Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: status == 'present'
              ? (isDark ? AppColors.lime : green)
              : AppColors.pink,
          shape: BoxShape.circle,
          border: Border.all(color: cardColor, width: 2),
        ),
      );
    }

    Widget rateBar(int? rate, {required bool onTeal}) {
      final value = (rate ?? 0) / 100;
      final low = rate != null && rate < 70;
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: LinearProgressIndicator(
          value: value,
          minHeight: 8,
          backgroundColor:
              onTeal ? Colors.white.withValues(alpha: 0.25) : borderColor,
          valueColor: AlwaysStoppedAnimation(
            low ? AppColors.pink : (onTeal ? AppColors.lime : AppColors.teal),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'حضوري' : 'Ma présence'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(presenceProvider.notifier).loadPresence(),
          child: Builder(
            builder: (context) {
              if (state.loading && presence.isEmpty) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state.hasError && presence.isEmpty) {
                return LoadErrorView(
                  onRetry: () =>
                      ref.read(presenceProvider.notifier).loadPresence(),
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  // Overall rate summary.
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.teal,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: isDark
                          ? null
                          : const [
                              BoxShadow(
                                color: AppColors.lime,
                                offset: Offset(5, 5),
                                blurRadius: 0,
                              ),
                            ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          presence.rate == null
                              ? (isAr
                                  ? 'ما فماش حصص مسجلة بعد'
                                  : 'Aucune séance enregistrée')
                              : (isAr
                                  ? '${presence.rate}% حضور هذا السداسي'
                                  : '${presence.rate}% de présence ce semestre'),
                          style: const TextStyle(
                            color: AppColors.cream,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        rateBar(presence.rate, onTeal: true),
                        const SizedBox(height: 10),
                        Text(
                          isAr
                              ? '${presence.present} حصة حاضرة · ${presence.absent} غياب'
                              : '${presence.present} séances présentes · ${presence.absent} absences',
                          style: TextStyle(
                            color: AppColors.cream.withValues(alpha: 0.85),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    isAr ? 'حسب المادة' : 'Par matière',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (presence.courses.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          isAr
                              ? 'الحضور يظهر هنا بعد أول حصة'
                              : 'Ta présence apparaîtra ici après la première séance',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    )
                  else
                    for (final course in presence.courses)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isAr
                                        ? course.courseNameAr
                                        : course.courseName,
                                    style: TextStyle(
                                      color: textColor,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Text(
                                  course.rate == null ? '—' : '${course.rate}%',
                                  style: TextStyle(
                                    color:
                                        course.rate != null && course.rate! < 70
                                            ? AppColors.pink
                                            : (isDark
                                                ? AppColors.tealLight
                                                : AppColors.teal),
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            rateBar(course.rate, onTeal: false),
                            const SizedBox(height: 8),
                            Text(
                              isAr
                                  ? '${course.present} حاضرة · ${course.absent} غياب'
                                  : '${course.present} présentes · ${course.absent} absences',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12),
                            ),
                            if (course.rate != null && course.rate! < 70) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Icon(Icons.warning_amber_rounded,
                                      size: 16, color: AppColors.pink),
                                  const SizedBox(width: 6),
                                  Text(
                                    isAr
                                        ? 'تنبيه — الحضور تحت 70%'
                                        : 'Attention — présence sous 70%',
                                    style: const TextStyle(
                                      color: AppColors.pink,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                  const SizedBox(height: 12),
                  Text(
                    isAr ? 'آخر الحصص' : 'Dernières séances',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (presence.recent.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          isAr
                              ? 'ما فماش حصص مسجلة بعد'
                              : 'Aucune séance enregistrée',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < presence.recent.length; i++) ...[
                            if (i > 0) Divider(color: borderColor, height: 1),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Row(
                                children: [
                                  dot(presence.recent[i].status),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isAr
                                              ? presence.recent[i].courseNameAr
                                              : presence.recent[i].courseName,
                                          style: TextStyle(
                                            color: textColor,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _dateLabel(
                                              presence.recent[i].date, isAr),
                                          style: const TextStyle(
                                              color: AppColors.muted,
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    presence.recent[i].status == 'present'
                                        ? (isAr ? 'حاضر' : 'Présent')
                                        : (isAr ? 'غايب' : 'Absent'),
                                    style: TextStyle(
                                      color: presence.recent[i].status ==
                                              'present'
                                          ? (isDark ? AppColors.lime : green)
                                          : AppColors.pink,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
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
