import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/platform.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';

/// In-app PDF viewer for a course file already saved on the phone
/// (downloaded first by CoursSection, so it also works offline).
///
/// pdfx has no Linux implementation, so on desktop the downloaded
/// file opens in the system reader (Evince/Okular on Fedora) from
/// this screen instead of failing silently.
class PdfViewerScreen extends ConsumerStatefulWidget {
  const PdfViewerScreen({
    super.key,
    required this.filePath,
    required this.title,
    this.heroId = '',
  });

  final String filePath;
  final String title;

  /// Hero tag shared with the cours card tile (plan 19).
  final String heroId;

  @override
  ConsumerState<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends ConsumerState<PdfViewerScreen> {
  PdfControllerPinch? _controller;
  int _pages = 0;
  bool _failed = false;
  bool _openedExternally = false;

  @override
  void initState() {
    super.initState();
    if (!isLinuxDesktop) {
      _controller = PdfControllerPinch(
        document: PdfDocument.openFile(widget.filePath),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _openInSystemReader() async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.file(widget.filePath));
    } catch (_) {}
    if (!ok) {
      try {
        await Process.start('xdg-open', [widget.filePath],
            mode: ProcessStartMode.detached);
        ok = true;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _openedExternally = ok);
    if (!ok) {
      final isAr = ref.read(localeProvider).languageCode == 'ar';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isAr
            ? 'ما نجمناش نحلّو الملف. تحقق اللي فما قارئ PDF في الـ PC.'
            : "Impossible d'ouvrir le fichier. Vérifie qu'un lecteur PDF est installé."),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (widget.heroId.isNotEmpty) ...[
              Hero(
                tag: 'cours-pdf-${widget.heroId}',
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9DCEB),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.picture_as_pdf,
                      color: AppColors.pink, size: 20),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (isLinuxDesktop)
            IconButton(
              tooltip:
                  isAr ? 'حل في قارئ الـ PC' : 'Ouvrir dans le lecteur du PC',
              icon: const Icon(Icons.open_in_new),
              onPressed: _openInSystemReader,
            ),
          if (_pages > 0 && _controller != null)
            Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: ValueListenableBuilder<int>(
                  valueListenable: _controller!.pageListenable,
                  builder: (context, page, _) => Text(
                    isAr ? 'صفحة $page / $_pages' : 'Page $page / $_pages',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: isLinuxDesktop
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 72,
                        color: isDark ? AppColors.lime : AppColors.teal,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isAr
                            ? 'الملف منزّل عندك. على الـ PC يتحل في قارئ PDF متاع النظام.'
                            : 'Fichier téléchargé. Sur PC, il s\'ouvre dans le lecteur PDF du système.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: FilledButton.icon(
                          onPressed: _openInSystemReader,
                          icon: const Icon(Icons.open_in_new),
                          label: Text(
                            _openedExternally
                                ? (isAr ? 'عاود حلّو' : 'Rouvrir le PDF')
                                : (isAr ? 'حل الـ PDF' : 'Ouvrir le PDF'),
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : _failed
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
                  controller: _controller!,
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
