import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../timetable/timetable_provider.dart';
import 'cours_provider.dart';

/// Professor « Mes cours »: his courses (from his timetable), the PDFs
/// he uploaded for each, upload (PDF only) with progress, delete with
/// confirmation. Students never see this screen or any upload button.
class MesCoursScreen extends ConsumerWidget {
  const MesCoursScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final profile = ref.watch(authProvider).profile;
    final entries = ref.watch(timetableProvider).entries;

    // Unique courses the professor teaches.
    final courses = <String, String>{};
    for (final e in entries) {
      final title = (isAr ? e.courseTitleAr : e.courseTitleFr).isNotEmpty
          ? (isAr ? e.courseTitleAr : e.courseTitleFr)
          : e.courseTitleFr;
      courses.putIfAbsent(e.courseId, () => title);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'دروسي' : 'Mes cours'),
      ),
      body: profile?.role != 'professor'
          ? Center(
              child: Text(isAr
                  ? 'الصفحة هذي للأساتذة برك'
                  : 'Cette page est réservée aux professeurs'),
            )
          : courses.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      isAr
                          ? 'ما عندكش مواد في الجدول توا'
                          : "Aucune matière dans ton emploi pour le moment",
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final course in courses.entries)
                      _CourseBlock(
                        courseId: course.key,
                        courseTitle: course.value,
                        professorUid: profile?.uid ?? '',
                        isAr: isAr,
                        isDark: isDark,
                      ),
                  ],
                ),
    );
  }
}

class _CourseBlock extends ConsumerWidget {
  const _CourseBlock({
    required this.courseId,
    required this.courseTitle,
    required this.professorUid,
    required this.isAr,
    required this.isDark,
  });

  final String courseId;
  final String courseTitle;
  final String professorUid;
  final bool isAr;
  final bool isDark;

  Future<void> _pickAndUpload(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    final file = picked?.files.single;
    if (file == null || file.path == null || !context.mounted) return;

    final defaultTitle =
        file.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final titleController = TextEditingController(text: defaultTitle);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'زيد درس PDF' : 'Ajouter un cours PDF'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              file.name,
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: titleController,
              decoration: InputDecoration(
                labelText: isAr ? 'عنوان الدرس' : 'Titre du cours',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'ابعث' : 'Envoyer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final title = titleController.text.trim().isEmpty
        ? defaultTitle
        : titleController.text.trim();

    final progress = ValueNotifier<double>(0);
    // Progress dialog (not dismissible while uploading).
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text(isAr ? 'قاعد يتبعث...' : 'Envoi en cours...'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (context, value, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(
                value: value > 0 ? value : null,
                color: AppColors.teal,
              ),
              const SizedBox(height: 10),
              Text('${(value * 100).round()}%'),
            ],
          ),
        ),
      ),
    );

    final ok = await ref.read(coursProvider(courseId).notifier).upload(
          filePath: file.path!,
          fileName: file.name,
          title: title,
          onProgress: (value) => progress.value = value,
        );
    if (!context.mounted) return;
    Navigator.of(context).pop(); // close progress dialog
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? (isAr
              ? 'تزاد الدرس، الطلبة ينجمو يشوفوه توا'
              : 'Cours ajouté, les étudiants peuvent le voir')
          : (isAr
              ? 'ما نجمناش نبعثو الملف توا، جرّب مرة أخرى'
              : "Envoi impossible pour le moment, réessaie")),
    ));
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, CoursPdf pdf) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'فسّخ الدرس' : 'Supprimer le cours'),
        content: Text(isAr
            ? 'باش تفسّخ «${pdf.title}»؟ الطلبة ما عادش ينجمو يشوفوه.'
            : 'Supprimer « ${pdf.title} » ? Les étudiants ne pourront '
                'plus le voir.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.pink),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'فسّخ' : 'Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final ok = await ref.read(coursProvider(courseId).notifier).delete(pdf);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? (isAr ? 'تفسّخ الدرس' : 'Cours supprimé')
          : (isAr
              ? 'ما نجمناش نفسّخو توا، جرّب مرة أخرى'
              : 'Suppression impossible pour le moment, réessaie')),
    ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(coursProvider(courseId));
    // « Mes cours » lists only the PDFs this professor uploaded.
    final mine =
        state.items.where((e) => e.professorId == professorUid).toList();
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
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
            children: [
              Expanded(
                child: Text(
                  courseTitle,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _pickAndUpload(context, ref),
                icon: const Icon(Icons.upload_file, size: 18),
                label: Text(isAr ? 'زيد PDF' : 'Ajouter un PDF'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (state.loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.failed)
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAr
                        ? 'ما نجمناش نجيبو الدروس توا'
                        : 'Impossible de charger les cours pour le moment',
                    style: TextStyle(color: textColor),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(coursProvider(courseId).notifier).load(),
                  child: Text(isAr ? 'عاود' : 'Réessayer'),
                ),
              ],
            )
          else if (mine.isEmpty)
            Text(
              isAr
                  ? 'ما زلت ما بعثت حتى درس للمادة هذي'
                  : "Tu n'as encore envoyé aucun cours pour cette matière",
              style: const TextStyle(color: AppColors.muted),
            )
          else
            for (final pdf in mine)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9DCEB),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.picture_as_pdf,
                          color: AppColors.pink, size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pdf.title.isNotEmpty ? pdf.title : pdf.fileName,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            [
                              if (pdf.pages > 0)
                                isAr
                                    ? '${pdf.pages} صفحة'
                                    : '${pdf.pages} pages',
                              pdf.sizeLabel,
                              if (!pdf.textExtracted)
                                isAr
                                    ? 'النص ما يتنحّاش'
                                    : 'texte non extractible',
                            ].join(' · '),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: isAr ? 'فسّخ' : 'Supprimer',
                      onPressed: () => _confirmDelete(context, ref, pdf),
                      icon: const Icon(Icons.delete_outline,
                          color: AppColors.pink),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
