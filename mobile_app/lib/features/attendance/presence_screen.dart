import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/platform.dart';
import '../../core/responsive.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/app_animations.dart';
import '../auth/auth_provider.dart';
import 'attendance_code_entry.dart';
import 'presence_provider.dart';

/// « Ma présence » (point vert, preview approved 2026-12-18): teal
/// summary card with the overall rate, per-matière rate bars with a
/// pink warning under 70%, and the latest sessions with green/pink
/// dots. Data: GET /attendance/mine, cached offline (silent).
///
/// On desktop this becomes the merged Présence page (preview
/// 2026-12-21): one page, no QR/camera — code entry on the left,
/// « Par matière » in the centre, « Dernières séances » on the right.
/// Android keeps this screen as-is and the QR scanner flow untouched.
class PresenceScreen extends ConsumerWidget {
  const PresenceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isDesktop) return const DesktopPresenceScreen();
    final state = ref.watch(presenceProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final palette = _Palette.of(context);
    final presence = state.presence;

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
                  _summaryCard(presence, isAr, palette),
                  const SizedBox(height: 24),
                  _sectionTitle(isAr ? 'حسب المادة' : 'Par matière', palette),
                  const SizedBox(height: 12),
                  if (presence.courses.isEmpty)
                    _emptyText(
                      isAr
                          ? 'الحضور يظهر هنا بعد أول حصة'
                          : 'Ta présence apparaîtra ici après la première séance',
                    )
                  else
                    for (final course in presence.courses)
                      _courseCard(course, isAr, palette),
                  const SizedBox(height: 12),
                  _sectionTitle(
                      isAr ? 'آخر الحصص' : 'Dernières séances', palette),
                  const SizedBox(height: 12),
                  if (presence.recent.isEmpty)
                    _emptyText(
                      isAr
                          ? 'ما فماش حصص مسجلة بعد'
                          : 'Aucune séance enregistrée',
                    )
                  else
                    _recentCard(presence, isAr, palette),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Desktop merged Présence: code entry (left) + par matière (centre)
/// + dernières séances (right), each column scrolling on its own.
/// Below the wide breakpoint (small desktop window) the same blocks
/// stack in one list — still one page, still no QR. The code entry
/// stays usable even while the presence lists load or fail.
class DesktopPresenceScreen extends ConsumerWidget {
  const DesktopPresenceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(presenceProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final palette = _Palette.of(context);
    final presence = state.presence;
    final showLists = !(presence.isEmpty && (state.loading || state.hasError));

    void reload() => ref.read(presenceProvider.notifier).loadPresence();

    Widget codeColumn({required bool scrollable}) {
      final children = <Widget>[
        AttendanceCodeEntry(onValidated: reload),
        if (showLists) ...[
          const SizedBox(height: 16),
          _summaryCard(presence, isAr, palette),
        ],
      ];
      if (!scrollable) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
      }
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: children,
      );
    }

    Widget coursesList({required bool scrollable}) {
      if (presence.courses.isEmpty) {
        return _emptyText(
          isAr
              ? 'الحضور يظهر هنا بعد أول حصة'
              : 'Ta présence apparaîtra ici après la première séance',
        );
      }
      final cards = [
        for (final course in presence.courses)
          _courseCard(course, isAr, palette),
      ];
      if (!scrollable) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: cards,
        );
      }
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: cards,
      );
    }

    Widget recentList({required bool scrollable}) {
      if (presence.recent.isEmpty) {
        return _emptyText(
          isAr ? 'ما فماش حصص مسجلة بعد' : 'Aucune séance enregistrée',
        );
      }
      final card = _recentCard(presence, isAr, palette);
      if (!scrollable) return card;
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [card],
      );
    }

    Widget listsPlaceholder() {
      if (state.loading) {
        return const Center(child: CircularProgressIndicator());
      }
      return LoadErrorView(onRetry: reload);
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (Navigator.of(context).canPop()) ...[
                    InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: palette.border),
                        ),
                        child: Icon(Icons.arrow_back,
                            color: palette.text, size: 20),
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr ? 'الحضور' : 'Présence',
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isAr
                              ? 'ادخل كود الحصة وتابع حضورك'
                              : 'Saisis le code de la séance et suis ta présence',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: isAr ? 'تحديث' : 'Actualiser',
                    icon: Icon(Icons.refresh, color: palette.text),
                    onPressed: reload,
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (isWideWidth(constraints.maxWidth)) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 340,
                            child: codeColumn(scrollable: true),
                          ),
                          const SizedBox(width: 20),
                          if (!showLists)
                            Expanded(child: listsPlaceholder())
                          else ...[
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _sectionTitle(
                                    isAr ? 'حسب المادة' : 'Par matière',
                                    palette,
                                  ),
                                  const SizedBox(height: 12),
                                  Expanded(
                                      child: coursesList(scrollable: true)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 4,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _sectionTitle(
                                    isAr ? 'آخر الحصص' : 'Dernières séances',
                                    palette,
                                  ),
                                  const SizedBox(height: 12),
                                  Expanded(child: recentList(scrollable: true)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }
                  // Small desktop window: same merged page, stacked.
                  return RefreshIndicator(
                    onRefresh: () async => reload(),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      children: [
                        codeColumn(scrollable: false),
                        const SizedBox(height: 24),
                        if (!showLists)
                          SizedBox(height: 240, child: listsPlaceholder())
                        else ...[
                          _sectionTitle(
                              isAr ? 'حسب المادة' : 'Par matière', palette),
                          const SizedBox(height: 12),
                          coursesList(scrollable: false),
                          const SizedBox(height: 12),
                          _sectionTitle(
                            isAr ? 'آخر الحصص' : 'Dernières séances',
                            palette,
                          ),
                          const SizedBox(height: 12),
                          recentList(scrollable: false),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces (mobile layout unchanged, reused by the desktop columns).

class _Palette {
  final bool isDark;
  final Color card;
  final Color border;
  final Color text;

  const _Palette({
    required this.isDark,
    required this.card,
    required this.border,
    required this.text,
  });

  factory _Palette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _Palette(
      isDark: isDark,
      card: isDark ? AppColors.darkSurface : Colors.white,
      border: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
      text: isDark ? AppColors.cream : AppColors.ink,
    );
  }
}

const _green = Color(0xFF65A30D);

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

Widget _dot(String status, _Palette palette) {
  return Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      color: status == 'present'
          ? (palette.isDark ? AppColors.lime : _green)
          : AppColors.pink,
      shape: BoxShape.circle,
      border: Border.all(color: palette.card, width: 2),
    ),
  );
}

Widget _rateBar(int? rate, {required bool onTeal, required _Palette palette}) {
  final value = (rate ?? 0) / 100;
  final low = rate != null && rate < 70;
  return AnimatedProgress(
    value: value,
    minHeight: 8,
    backgroundColor:
        onTeal ? Colors.white.withValues(alpha: 0.25) : palette.border,
    color: low ? AppColors.pink : (onTeal ? AppColors.lime : AppColors.teal),
  );
}

Widget _sectionTitle(String text, _Palette palette) {
  return Text(
    text,
    style: TextStyle(
      color: palette.text,
      fontSize: 18,
      fontWeight: FontWeight.bold,
    ),
  );
}

Widget _emptyText(String text) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Center(
      child: Text(
        text,
        style: const TextStyle(color: AppColors.muted),
      ),
    ),
  );
}

Widget _summaryCard(MyPresence presence, bool isAr, _Palette palette) {
  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppColors.teal,
      borderRadius: BorderRadius.circular(24),
      boxShadow: palette.isDark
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
              ? (isAr ? 'ما فماش حصص مسجلة بعد' : 'Aucune séance enregistrée')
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
        _rateBar(presence.rate, onTeal: true, palette: palette),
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
  );
}

Widget _courseCard(PresenceCourse course, bool isAr, _Palette palette) {
  return Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: palette.card,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: palette.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isAr ? course.courseNameAr : course.courseName,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              course.rate == null ? '—' : '${course.rate}%',
              style: TextStyle(
                color: course.rate != null && course.rate! < 70
                    ? AppColors.pink
                    : (palette.isDark ? AppColors.tealLight : AppColors.teal),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _rateBar(course.rate, onTeal: false, palette: palette),
        const SizedBox(height: 8),
        Text(
          isAr
              ? '${course.present} حاضرة · ${course.absent} غياب'
              : '${course.present} présentes · ${course.absent} absences',
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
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
  );
}

Widget _recentCard(MyPresence presence, bool isAr, _Palette palette) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    decoration: BoxDecoration(
      color: palette.card,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: palette.border),
    ),
    child: Column(
      children: [
        for (var i = 0; i < presence.recent.length; i++) ...[
          if (i > 0) Divider(color: palette.border, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                _dot(presence.recent[i].status, palette),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr
                            ? presence.recent[i].courseNameAr
                            : presence.recent[i].courseName,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _dateLabel(presence.recent[i].date, isAr),
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  presence.recent[i].status == 'present'
                      ? (isAr ? 'حاضر' : 'Présent')
                      : (isAr ? 'غايب' : 'Absent'),
                  style: TextStyle(
                    color: presence.recent[i].status == 'present'
                        ? (palette.isDark ? AppColors.lime : _green)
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
  );
}
