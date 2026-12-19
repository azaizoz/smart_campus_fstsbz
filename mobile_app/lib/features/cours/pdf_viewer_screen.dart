import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';

import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';

/// In-app PDF viewer for a course file already saved on the phone
/// (downloaded first by CoursSection, so it also works offline).
class PdfViewerScreen extends ConsumerStatefulWidget {
  const PdfViewerScreen({
    super.key,
    required this.filePath,
    required this.title,
  });

  final String filePath;
  final String title;

  @override
  ConsumerState<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends ConsumerState<PdfViewerScreen> {
  late final PdfControllerPinch _controller;
  int _pages = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = PdfControllerPinch(
      document: PdfDocument.openFile(widget.filePath),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_pages > 0)
            Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: ValueListenableBuilder<int>(
                  valueListenable: _controller.pageListenable,
                  builder: (context, page, _) => Text(
                    isAr ? 'صفحة $page / $_pages' : 'Page $page / $_pages',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: _failed
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  isAr
                      ? 'ما نجمناش نحلّو الملف هذا. جرّب تنزّلو مرة أخرى.'
                      : "Impossible d'ouvrir ce fichier. Essaie de le "
                          'télécharger à nouveau.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : PdfViewPinch(
              controller: _controller,
              backgroundDecoration: const BoxDecoration(
                color: AppColors.cream,
              ),
              onDocumentLoaded: (document) {
                if (mounted) setState(() => _pages = document.pagesCount);
              },
              onDocumentError: (_) {
                if (mounted) setState(() => _failed = true);
              },
            ),
    );
  }
}
