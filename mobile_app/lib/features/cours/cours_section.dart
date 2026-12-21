import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_animations.dart';
import '../auth/auth_provider.dart';
import 'cours_provider.dart';

/// « Cours » section inside a matière: the professor's PDFs for this
/// course — open in-app, download for offline, or ask the AI about one.
class CoursSection extends ConsumerWidget {
  const CoursSection({
    super.key,
    required this.courseId,
    required this.courseTitle,
  });

  final String courseId;
  final String courseTitle;

  void _askAi(BuildContext context, {CoursPdf? pdf}) {
    final params = <String, String>{
      'courseId': courseId,
      if (courseTitle.isNotEmpty) 'courseTitle': courseTitle,
      if (pdf != null) 'pdfId': pdf.id,
      if (pdf != null) 'pdfTitle': pdf.title,
    };
    final query = params.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    context.push('/chatbot?$query');
  }

  Future<void> _open(
      BuildContext context, WidgetRef ref, CoursPdf pdf, bool isAr) async {
    final path =
        await ref.read(coursProvider(courseId).notifier).ensureLocal(pdf);
    // View counter for the professor (best-effort, never blocks opening).
    ref.read(coursProvider(courseId).notifier).markViewed(pdf);
    if (!context.mounted) return;
    if (path == null) {
      showAppToast(
        context,
        isAr
            ? 'ما نجمناش نحلّو الملف توا، جرّب مرة أخرى'
            : "Impossible d'ouvrir le fichier pour le moment, réessaie",
      );
      return;
    }
    context.push('/cours/view',
        extra: {'path': path, 'title': pdf.title, 'id': pdf.id});
  }

  Future<void> _download(
      BuildContext context, WidgetRef ref, CoursPdf pdf, bool isAr) async {
    final path = await ref.read(coursProvider(courseId).notifier).download(pdf);
    if (!context.mounted) return;
    showAppToast(
      context,
      path != null
          ? (isAr
              ? 'تنزّل الدرس على التليفون، يخدم بلا connexion'
              : 'Cours téléchargé, disponible hors ligne')
          : (isAr
              ? 'ما نجمناش ننزّلو الملف توا، جرّب مرة أخرى'
              : 'Téléchargement impossible pour le moment, réessaie'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final state = ref.watch(coursProvider(courseId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                isAr ? 'الدروس (PDF)' : 'Cours (PDF)',
                style: TextStyle(
                  color: textColor,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => _askAi(context),
              icon: const Icon(Icons.smart_toy_outlined, size: 18),
              label: Text(isAr ? 'اسأل الذكاء' : "Demander à l'IA"),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (state.loading && state.items.isEmpty)
          const ShimmerList(count: 2, height: 76)
        else if (state.failed && state.items.isEmpty)
          _messageCard(
            context,
            isAr: isAr,
            text: isAr
                ? 'ما نجمناش نجيبو الدروس توا'
                : 'Impossible de charger les cours pour le moment',
            actionLabel: isAr ? 'عاود' : 'Réessayer',
            onAction: () => ref.read(coursProvider(courseId).notifier).load(),
          )
        else if (state.items.isEmpty)
          _messageCard(
            context,
            isAr: isAr,
            text: isAr
                ? 'ما فماش دروس PDF للمادة هذي توا'
                : 'Aucun cours PDF pour cette matière pour le moment',
          )
        else
          ...state.items.asMap().entries.map(
                (e) => FadeSlideIn(
                  index: e.key,
                  child: _pdfCard(context, ref, e.value, state, isAr, isDark),
                ),
              ),
      ],
    );
  }

  Widget _messageCard(
    BuildContext context, {
    required bool isAr,
    required String text,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
        ),
      ),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? AppColors.cream : AppColors.ink,
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }

  Widget _pdfCard(
    BuildContext context,
    WidgetRef ref,
    CoursPdf pdf,
    CoursState state,
    bool isAr,
    bool isDark,
  ) {
    final downloaded = state.downloadedIds.contains(pdf.id);
    final busy = state.busyId == pdf.id;
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final meta = <String>[
      if (pdf.pages > 0) isAr ? '${pdf.pages} صفحة' : '${pdf.pages} pages',
      pdf.sizeLabel,
      if (pdf.professorName.isNotEmpty) pdf.professorName,
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Hero(
                tag: 'cours-pdf-${pdf.id}',
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9DCEB),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.picture_as_pdf,
                      color: AppColors.pink, size: 26),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pdf.title.isNotEmpty ? pdf.title : pdf.fileName,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (downloaded)
                const Icon(Icons.check_circle, color: AppColors.teal, size: 22),
            ],
          ),
          if (!pdf.textExtracted) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF3A3542) : const Color(0xFFFFEFC2),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                isAr
                    ? 'النص ما يتنحّاش من الملف — الذكاء ما ينجمش يقراه'
                    : "Texte non extractible — l'IA ne peut pas le lire",
                style: TextStyle(
                  color: isDark ? AppColors.yellow : AppColors.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : () => _open(context, ref, pdf, isAr),
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.menu_book_outlined, size: 18),
                  label: Text(isAr ? 'افتح' : 'Ouvrir'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: busy || downloaded
                    ? null
                    : () => _download(context, ref, pdf, isAr),
                icon: Icon(
                  downloaded ? Icons.download_done : Icons.download,
                  size: 18,
                ),
                label: Text(downloaded
                    ? (isAr ? 'منزّل' : 'Téléchargé')
                    : (isAr ? 'نزّل' : 'Télécharger')),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: isAr ? 'اسأل الذكاء' : "Demander à l'IA",
                onPressed:
                    pdf.textExtracted ? () => _askAi(context, pdf: pdf) : null,
                icon: const Icon(Icons.smart_toy_outlined),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
