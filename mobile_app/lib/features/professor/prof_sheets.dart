import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/contracts/models.dart';
import '../attendance/attendance_service.dart';
import '../auth/auth_provider.dart';
import '../cours/cours_provider.dart';
import '../timetable/timetable_provider.dart';
import 'prof_data.dart';
import 'prof_theme.dart';

// ---------------------------------------------------------------------------
// QR présence sheet: real rotating code, session code, expiry countdown
// (only the countdown text repaints each second), Fermer closes session.
// ---------------------------------------------------------------------------
Future<void> showProfQrSheet(BuildContext context, TimetableEntry entry) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProfQrSheet(entry: entry),
  );
}

class _ProfQrSheet extends ConsumerStatefulWidget {
  const _ProfQrSheet({required this.entry});
  final TimetableEntry entry;
  @override
  ConsumerState<_ProfQrSheet> createState() => _ProfQrSheetState();
}

class _ProfQrSheetState extends ConsumerState<_ProfQrSheet> {
  AttendanceSession? _session;
  final _qr = ValueNotifier<AttendanceQr?>(null);
  final _seconds = ValueNotifier<int>(0);
  final _present = ValueNotifier<int>(0);
  Timer? _timer;
  bool _failed = false;
  bool _closing = false;

  AttendanceService get _service =>
      AttendanceService(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final session = await _service.createSession(widget.entry.id);
      if (!mounted) return;
      _session = session;
      await _refresh();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _refresh() async {
    final session = _session;
    if (session == null) return;
    try {
      final qr = await _service.fetchQr(session.id);
      final present = await _service.getPresent(session.id);
      if (!mounted) return;
      _qr.value = qr;
      _seconds.value = qr.secondsLeft;
      _present.value = present.where((p) => p.status == 'present').length;
    } catch (_) {
      // Keep the last code; next tick retries at expiry.
    }
  }

  void _tick() {
    if (_qr.value == null) return;
    if (_seconds.value <= 1) {
      _refresh();
    } else {
      _seconds.value -= 1;
    }
  }

  Future<void> _close() async {
    final session = _session;
    setState(() => _closing = true);
    if (session != null) {
      try {
        await _service.closeSession(session.id);
      } catch (_) {
        // Best-effort: the sheet can be closed later from Classes.
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _qr.dispose();
    _seconds.dispose();
    _present.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final e = widget.entry;
    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, 20 + MediaQuery.of(context).viewPadding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
                color: p.line, borderRadius: BorderRadius.circular(999)),
          ),
          const SizedBox(height: 16),
          Text(
            isAr && e.courseTitleAr.isNotEmpty
                ? e.courseTitleAr
                : e.courseTitleFr,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: p.ink, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '${profGroupLabel(e.groupId, const [])} · ${e.roomLabel} · '
            '${profTime(e.startMinute)}–${profTime(e.endMinute)}',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 18),
          if (_failed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Text(
                isAr
                    ? 'ما نجمناش نفتحو جلسة الحضور توا، جرّب مرة أخرى'
                    : "Impossible d'ouvrir la séance de présence, réessaie",
                textAlign: TextAlign.center,
                style: TextStyle(color: p.red),
              ),
            )
          else
            ValueListenableBuilder<AttendanceQr?>(
              valueListenable: _qr,
              builder: (context, qr, _) {
                if (qr == null) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: CircularProgressIndicator(),
                  );
                }
                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.line),
                      ),
                      child: QrImageView(
                        data: qr.token,
                        size: 208,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      qr.code,
                      style: TextStyle(
                          color: p.ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2),
                    ),
                    const SizedBox(height: 6),
                    // Only this line repaints every second.
                    ValueListenableBuilder<int>(
                      valueListenable: _seconds,
                      builder: (context, seconds, _) => Text(
                        isAr
                            ? 'الكود يتبدّل بعد $seconds ثانية'
                            : 'Nouveau code dans $seconds s',
                        style: TextStyle(color: p.muted, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<int>(
                      valueListenable: _present,
                      builder: (context, count, _) => ProfTag(
                        label: isAr ? 'الحاضرون: $count' : 'Présents : $count',
                        bg: p.greenSoft,
                        fg: p.green,
                        icon: Icons.check_circle_outline,
                      ),
                    ),
                  ],
                );
              },
            ),
          const SizedBox(height: 20),
          ProfButton(
            label: isAr ? 'سكّر الجلسة' : 'Fermer la séance',
            icon: Icons.close,
            expand: true,
            onPressed: _closing ? null : _close,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Upload PDF sheet: file, editable title, subject, destination classes
// (pre-selected), notify switch ON, Brouillon / Publier.
// ---------------------------------------------------------------------------
Future<void> showProfUploadSheet(
  BuildContext context, {
  String? initialCourseId,
}) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
  );
  final file = picked?.files.single;
  if (file == null || file.path == null || !context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProfUploadSheet(
      filePath: file.path!,
      fileName: file.name,
      fileSize: file.size,
      initialCourseId: initialCourseId,
    ),
  );
}

class _ProfUploadSheet extends ConsumerStatefulWidget {
  const _ProfUploadSheet({
    required this.filePath,
    required this.fileName,
    required this.fileSize,
    this.initialCourseId,
  });
  final String filePath;
  final String fileName;
  final int fileSize;
  final String? initialCourseId;
  @override
  ConsumerState<_ProfUploadSheet> createState() => _ProfUploadSheetState();
}

class _ProfUploadSheetState extends ConsumerState<_ProfUploadSheet> {
  late final _title = TextEditingController(
      text: widget.fileName
          .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''));
  String? _courseId;
  final Set<String> _groups = {};
  bool _notify = true;
  bool _busy = false;
  final _progress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _courseId = widget.initialCourseId;
  }

  @override
  void dispose() {
    _title.dispose();
    _progress.dispose();
    super.dispose();
  }

  String get _sizeLabel {
    final mb = widget.fileSize / (1024 * 1024);
    return mb >= 0.1
        ? '${mb.toStringAsFixed(1)} MB'
        : '${(widget.fileSize / 1024).toStringAsFixed(0)} KB';
  }

  Future<void> _submit(bool publish, bool isAr) async {
    final courseId = _courseId;
    if (courseId == null) return;
    if (publish && _groups.isEmpty) {
      profSnack(
          context,
          isAr
              ? 'اختار على الأقل قسم واحد باش تنشر'
              : 'Choisis au moins une classe pour publier');
      return;
    }
    setState(() => _busy = true);
    final ok = await ref.read(coursProvider(courseId).notifier).upload(
          filePath: widget.filePath,
          fileName: widget.fileName,
          title:
              _title.text.trim().isEmpty ? widget.fileName : _title.text.trim(),
          status: publish ? 'published' : 'draft',
          groupIds: _groups.toList(),
          notify: _notify,
          onProgress: (v) => _progress.value = v,
        );
    if (!mounted) return;
    if (ok) {
      await ref.read(profDataProvider.notifier).refreshPdfs();
      if (!mounted) return;
      Navigator.of(context).pop();
      profSnack(
          context,
          publish
              ? (isAr
                  ? 'تنشر الدرس، الطلبة ينجمو يشوفوه توا'
                  : 'Cours publié, les étudiants peuvent le voir')
              : (isAr
                  ? 'تسجّل كمسودّة، ما يشوفو حد غيرك'
                  : 'Enregistré en brouillon, visible par toi seul'));
    } else {
      setState(() => _busy = false);
      profSnack(
          context,
          isAr
              ? 'ما نجمناش نبعثو الملف توا، جرّب مرة أخرى'
              : "Envoi impossible pour le moment, réessaie");
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final entries = ref.watch(timetableProvider).entries;
    final classes = ref.watch(profDataProvider).classes;
    final subjects = profSubjects(entries);
    _courseId ??= subjects.isEmpty ? null : subjects.first.courseId;
    final subject = subjects.where((s) => s.courseId == _courseId).firstOrNull;
    // Pre-select every class of the subject the first time it is shown.
    if (subject != null && _groups.isEmpty && !_busy) {
      _groups.addAll(subject.groupIds);
    }

    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: p.muted),
          filled: true,
          fillColor: p.panel2,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: p.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: p.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: p.petrol),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                    color: p.line, borderRadius: BorderRadius.circular(999)),
              ),
            ),
            const SizedBox(height: 16),
            Text(isAr ? 'زيد درس PDF' : 'Ajouter un cours PDF',
                style: TextStyle(
                    color: p.ink, fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: p.card(color: p.panel2),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                        color: p.redSoft,
                        borderRadius: BorderRadius.circular(11)),
                    child: Icon(Icons.picture_as_pdf, color: p.red, size: 22),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: p.ink, fontWeight: FontWeight.w600)),
                        Text(_sizeLabel,
                            style: TextStyle(color: p.muted, fontSize: 12.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _title,
              style: TextStyle(color: p.ink),
              decoration: deco(isAr ? 'عنوان الدرس' : 'Titre du cours'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _courseId,
              dropdownColor: p.panel,
              style: TextStyle(color: p.ink),
              decoration: deco(isAr ? 'المادة' : 'Matière'),
              items: [
                for (final s in subjects)
                  DropdownMenuItem(
                      value: s.courseId, child: Text(s.title(isAr))),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                        _courseId = value;
                        _groups.clear();
                      }),
            ),
            const SizedBox(height: 16),
            Text(isAr ? 'الأقسام المستقبلة' : 'Classes destinataires',
                style: TextStyle(
                    color: p.ink, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (subject == null || subject.groupIds.isEmpty)
              Text(
                  isAr
                      ? 'ما عندكش أقسام للمادة هذي'
                      : 'Aucune classe pour cette matière',
                  style: TextStyle(color: p.muted))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final groupId in subject.groupIds)
                    FilterChip(
                      label: Text(profGroupLabel(groupId, classes)),
                      selected: _groups.contains(groupId),
                      selectedColor: p.petrolSoft,
                      checkmarkColor: p.petrol,
                      backgroundColor: p.panel2,
                      side: BorderSide(color: p.line),
                      labelStyle: TextStyle(
                          color: _groups.contains(groupId) ? p.petrol : p.muted,
                          fontWeight: FontWeight.w600),
                      onSelected: _busy
                          ? null
                          : (selected) => setState(() => selected
                              ? _groups.add(groupId)
                              : _groups.remove(groupId)),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _notify,
              activeThumbColor: p.petrol,
              title: Text(
                  isAr
                      ? 'أعلم الطلبة عند النشر'
                      : 'Notifier les étudiants à la publication',
                  style: TextStyle(color: p.ink, fontSize: 14)),
              onChanged: _busy ? null : (v) => setState(() => _notify = v),
            ),
            if (_busy) ...[
              ValueListenableBuilder<double>(
                valueListenable: _progress,
                builder: (context, value, _) => Column(
                  children: [
                    LinearProgressIndicator(
                      value: value > 0 ? value : null,
                      color: p.petrol,
                      backgroundColor: p.panel2,
                    ),
                    const SizedBox(height: 6),
                    Text('${(value * 100).round()}%',
                        style: TextStyle(color: p.muted, fontSize: 12.5)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: ProfButton(
                    label: isAr ? 'مسودّة' : 'Brouillon',
                    icon: Icons.edit_note_outlined,
                    primary: false,
                    expand: true,
                    onPressed: _busy ? null : () => _submit(false, isAr),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ProfButton(
                    label: isAr ? 'انشر' : 'Publier',
                    icon: Icons.publish_outlined,
                    expand: true,
                    onPressed: _busy ? null : () => _submit(true, isAr),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Edit destination classes / title of an existing PDF (kebab action).
Future<void> showProfEditPdfSheet(BuildContext context, CoursPdf pdf) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProfEditPdfSheet(pdf: pdf),
  );
}

class _ProfEditPdfSheet extends ConsumerStatefulWidget {
  const _ProfEditPdfSheet({required this.pdf});
  final CoursPdf pdf;
  @override
  ConsumerState<_ProfEditPdfSheet> createState() => _ProfEditPdfSheetState();
}

class _ProfEditPdfSheetState extends ConsumerState<_ProfEditPdfSheet> {
  late final _title = TextEditingController(text: widget.pdf.title);
  late final Set<String> _groups = {...widget.pdf.groupIds};
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final entries = ref.watch(timetableProvider).entries;
    final classes = ref.watch(profDataProvider).classes;
    final subject = profSubjects(entries)
        .where((s) => s.courseId == widget.pdf.courseId)
        .firstOrNull;
    final available = subject?.groupIds ?? const <String>{};

    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                  color: p.line, borderRadius: BorderRadius.circular(999)),
            ),
          ),
          const SizedBox(height: 16),
          Text(isAr ? 'عدّل الدرس' : 'Modifier le cours',
              style: TextStyle(
                  color: p.ink, fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            style: TextStyle(color: p.ink),
            decoration: InputDecoration(
              labelText: isAr ? 'عنوان الدرس' : 'Titre du cours',
              labelStyle: TextStyle(color: p.muted),
              filled: true,
              fillColor: p.panel2,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: p.line)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: p.line)),
            ),
          ),
          const SizedBox(height: 16),
          Text(isAr ? 'الأقسام المستقبلة' : 'Classes destinataires',
              style: TextStyle(
                  color: p.ink, fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final groupId in available)
                FilterChip(
                  label: Text(profGroupLabel(groupId, classes)),
                  selected: _groups.contains(groupId),
                  selectedColor: p.petrolSoft,
                  checkmarkColor: p.petrol,
                  backgroundColor: p.panel2,
                  side: BorderSide(color: p.line),
                  labelStyle: TextStyle(
                      color: _groups.contains(groupId) ? p.petrol : p.muted,
                      fontWeight: FontWeight.w600),
                  onSelected: _busy
                      ? null
                      : (selected) => setState(() => selected
                          ? _groups.add(groupId)
                          : _groups.remove(groupId)),
                ),
            ],
          ),
          const SizedBox(height: 18),
          ProfButton(
            label: isAr ? 'سجّل' : 'Enregistrer',
            expand: true,
            onPressed: _busy
                ? null
                : () async {
                    if (!widget.pdf.isDraft && _groups.isEmpty) {
                      profSnack(
                          context,
                          isAr
                              ? 'اختار على الأقل قسم واحد'
                              : 'Choisis au moins une classe');
                      return;
                    }
                    setState(() => _busy = true);
                    final ok = await ref
                        .read(coursProvider(widget.pdf.courseId).notifier)
                        .updatePdf(widget.pdf,
                            title: _title.text.trim(),
                            groupIds: _groups.toList());
                    if (!context.mounted) return;
                    if (ok) {
                      await ref.read(profDataProvider.notifier).refreshPdfs();
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      profSnack(
                          context,
                          isAr
                              ? 'تسجّلت التعديلات'
                              : 'Modifications enregistrées');
                    } else {
                      setState(() => _busy = false);
                      profSnack(
                          context,
                          isAr
                              ? 'ما نجمناش نسجّلو توا، جرّب مرة أخرى'
                              : "Enregistrement impossible, réessaie");
                    }
                  },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Announcement editor — own classes only.
// ---------------------------------------------------------------------------
Future<void> showProfAnnouncementSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ProfAnnouncementSheet(),
  );
}

class _ProfAnnouncementSheet extends ConsumerStatefulWidget {
  const _ProfAnnouncementSheet();
  @override
  ConsumerState<_ProfAnnouncementSheet> createState() =>
      _ProfAnnouncementSheetState();
}

class _ProfAnnouncementSheetState
    extends ConsumerState<_ProfAnnouncementSheet> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final Set<String> _groups = {};
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final classes = ref.watch(profDataProvider).classes;
    final groupIds = <String>{for (final c in classes) c.groupId};

    InputDecoration deco(String label, {String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          labelStyle: TextStyle(color: p.muted),
          hintStyle: TextStyle(color: p.muted),
          filled: true,
          fillColor: p.panel2,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: p.line)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: p.line)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: p.petrol)),
        );

    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                    color: p.line, borderRadius: BorderRadius.circular(999)),
              ),
            ),
            const SizedBox(height: 16),
            Text(isAr ? 'انشر إعلان' : 'Publier une annonce',
                style: TextStyle(
                    color: p.ink, fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
                isAr
                    ? 'يوصل كان لأقسامك انت'
                    : 'Visible uniquement par tes classes',
                style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 14),
            TextField(
              controller: _title,
              style: TextStyle(color: p.ink),
              decoration: deco(isAr ? 'العنوان' : 'Titre'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _body,
              style: TextStyle(color: p.ink),
              minLines: 3,
              maxLines: 6,
              decoration: deco(isAr ? 'النص' : 'Message'),
            ),
            const SizedBox(height: 16),
            Text(isAr ? 'الأقسام' : 'Classes',
                style: TextStyle(
                    color: p.ink, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final groupId in groupIds)
                  FilterChip(
                    label: Text(profGroupLabel(groupId, classes)),
                    selected: _groups.contains(groupId),
                    selectedColor: p.petrolSoft,
                    checkmarkColor: p.petrol,
                    backgroundColor: p.panel2,
                    side: BorderSide(color: p.line),
                    labelStyle: TextStyle(
                        color: _groups.contains(groupId) ? p.petrol : p.muted,
                        fontWeight: FontWeight.w600),
                    onSelected: _busy
                        ? null
                        : (selected) => setState(() => selected
                            ? _groups.add(groupId)
                            : _groups.remove(groupId)),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            ProfButton(
              label: isAr ? 'انشر الإعلان' : "Publier l'annonce",
              icon: Icons.campaign_outlined,
              expand: true,
              onPressed: _busy
                  ? null
                  : () async {
                      if (_title.text.trim().isEmpty ||
                          _body.text.trim().isEmpty) {
                        profSnack(
                            context,
                            isAr
                                ? 'عمّر العنوان والنص'
                                : 'Remplis le titre et le message');
                        return;
                      }
                      if (_groups.isEmpty) {
                        profSnack(
                            context,
                            isAr
                                ? 'اختار على الأقل قسم واحد'
                                : 'Choisis au moins une classe');
                        return;
                      }
                      setState(() => _busy = true);
                      final ok = await ref
                          .read(profDataProvider.notifier)
                          .publishAnnouncement(
                            title: _title.text.trim(),
                            body: _body.text.trim(),
                            groupIds: _groups.toList(),
                            isAr: isAr,
                          );
                      if (!context.mounted) return;
                      if (ok) {
                        Navigator.of(context).pop();
                        profSnack(
                            context,
                            isAr
                                ? 'تنشر الإعلان ووصل لأقسامك'
                                : 'Annonce publiée pour tes classes');
                      } else {
                        setState(() => _busy = false);
                        profSnack(
                            context,
                            isAr
                                ? 'ما نجمناش ننشرو توا، جرّب مرة أخرى'
                                : "Publication impossible, réessaie");
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Grade entry (preserved professor Notes function, from Plus):
// pick subject + class, roster with TP/DS/Examen, publish toggle.
// Lazy: roster + grades load only when this screen opens.
// ---------------------------------------------------------------------------
class ProfGradesScreen extends ConsumerStatefulWidget {
  const ProfGradesScreen({super.key});
  @override
  ConsumerState<ProfGradesScreen> createState() => _ProfGradesScreenState();
}

class _ProfGradesScreenState extends ConsumerState<ProfGradesScreen> {
  String? _courseId;
  String? _groupId;
  bool _loading = false;
  bool _failed = false;
  List<Map<String, dynamic>> _students = const [];
  Map<String, Grade> _grades = const {};

  Future<void> _load() async {
    final courseId = _courseId;
    final groupId = _groupId;
    if (courseId == null || groupId == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait([
        api.getJson(
            '/grades/students?groupId=${Uri.encodeQueryComponent(groupId)}'),
        api.getJson(
            '/grades?courseId=${Uri.encodeQueryComponent(courseId)}&groupId=${Uri.encodeQueryComponent(groupId)}'),
      ]);
      final students = (results[0]['students'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .where(
              (s) => (s['courseIds'] as List? ?? const []).contains(courseId))
          .toList();
      final grades = <String, Grade>{};
      for (final raw in (results[1]['grades'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final grade = Grade.fromJson(raw);
        grades[grade.studentId] = grade;
      }
      if (!mounted) return;
      setState(() {
        _students = students;
        _grades = grades;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _editGrade(
      Map<String, dynamic> student, Grade? grade, bool isAr) async {
    final tp = TextEditingController(
        text: grade?.tp?.toString().replaceAll('.0', '') ?? '');
    final ds = TextEditingController(
        text: grade?.ds?.toString().replaceAll('.0', '') ?? '');
    final examen = TextEditingController(
        text: grade?.examen?.toString().replaceAll('.0', '') ?? '');
    var published = grade?.published ?? false;
    final p = ProfPalette.of(context);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: p.panel,
          title: Text(
            isAr && (student['fullNameAr'] as String? ?? '').isNotEmpty
                ? student['fullNameAr'] as String
                : student['fullNameFr'] as String? ?? '',
            style: TextStyle(color: p.ink, fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, controller) in [
                ('TP /20', tp),
                ('DS /30', ds),
                (isAr ? 'الامتحان /50' : 'Examen /50', examen),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controller,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(color: p.ink),
                    decoration: InputDecoration(
                      labelText: label,
                      labelStyle: TextStyle(color: p.muted),
                      filled: true,
                      fillColor: p.panel2,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: p.line)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: p.line)),
                    ),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: published,
                activeThumbColor: p.petrol,
                title: Text(isAr ? 'منشورة للطالب' : 'Publiée pour l\'étudiant',
                    style: TextStyle(color: p.ink, fontSize: 14)),
                onChanged: (v) => setDialogState(() => published = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(isAr ? 'إلغاء' : 'Annuler',
                  style: TextStyle(color: p.muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: p.petrol,
                  foregroundColor:
                      p.isDark ? const Color(0xFF0E2230) : Colors.white),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(isAr ? 'سجّل' : 'Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    double? parse(TextEditingController c) =>
        double.tryParse(c.text.trim().replaceAll(',', '.'));
    final tpValue = parse(tp);
    final dsValue = parse(ds);
    final examenValue = parse(examen);
    bool valid(double? v, double max) => v == null || (v >= 0 && v <= max);
    if (!valid(tpValue, 20) || !valid(dsValue, 30) || !valid(examenValue, 50)) {
      profSnack(
          context,
          isAr
              ? 'النتائج لازم تكون بين 0 والحد الأقصى'
              : 'Les notes doivent rester entre 0 et le maximum');
      return;
    }
    try {
      await ref.read(apiClientProvider).postJson('/grades', {
        'courseId': _courseId,
        'studentId': student['uid'],
        'tp': tpValue,
        'ds': dsValue,
        'examen': examenValue,
        'published': published,
      });
      if (!mounted) return;
      profSnack(context, isAr ? 'تسجّلت النتيجة' : 'Note enregistrée');
      await _load();
    } catch (_) {
      if (mounted) {
        profSnack(
            context,
            isAr
                ? 'ما نجمناش نسجّلو النتيجة توا'
                : "Impossible d'enregistrer la note");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final entries = ref.watch(timetableProvider).entries;
    final classes = ref.watch(profDataProvider).classes;
    final subjects = profSubjects(entries);
    _courseId ??= subjects.isEmpty ? null : subjects.first.courseId;
    final subject = subjects.where((s) => s.courseId == _courseId).firstOrNull;
    if (subject != null &&
        (_groupId == null || !subject.groupIds.contains(_groupId))) {
      _groupId = subject.groupIds.isEmpty ? null : subject.groupIds.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_loading && _students.isEmpty) _load();
      });
    }

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg,
        foregroundColor: p.ink,
        elevation: 0,
        title: Text(isAr ? 'إدخال النتائج' : 'Saisie des notes',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _courseId,
                  dropdownColor: p.panel,
                  style: TextStyle(color: p.ink),
                  decoration: InputDecoration(
                    labelText: isAr ? 'المادة' : 'Matière',
                    labelStyle: TextStyle(color: p.muted),
                    filled: true,
                    fillColor: p.panel,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: p.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: p.line)),
                  ),
                  items: [
                    for (final s in subjects)
                      DropdownMenuItem(
                          value: s.courseId, child: Text(s.title(isAr))),
                  ],
                  onChanged: (value) => setState(() {
                    _courseId = value;
                    _groupId = null;
                    _students = const [];
                    _grades = const {};
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _groupId,
                  dropdownColor: p.panel,
                  style: TextStyle(color: p.ink),
                  decoration: InputDecoration(
                    labelText: isAr ? 'القسم' : 'Classe',
                    labelStyle: TextStyle(color: p.muted),
                    filled: true,
                    fillColor: p.panel,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: p.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: p.line)),
                  ),
                  items: [
                    for (final g in subject?.groupIds ?? const <String>{})
                      DropdownMenuItem(
                          value: g, child: Text(profGroupLabel(g, classes))),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _groupId = value;
                      _students = const [];
                      _grades = const {};
                    });
                    _load();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            Column(
              children: [
                Text(
                    isAr
                        ? 'ما نجمناش نجيبو القائمة توا'
                        : 'Impossible de charger la liste',
                    style: TextStyle(color: p.red)),
                const SizedBox(height: 10),
                ProfButton(
                    label: isAr ? 'عاود' : 'Réessayer',
                    primary: false,
                    onPressed: _load),
              ],
            )
          else if (_students.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                  isAr
                      ? 'ما فماش طلبة في القسم هذا'
                      : 'Aucun étudiant dans cette classe',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted)),
            )
          else
            for (final student in _students)
              Builder(builder: (context) {
                final grade = _grades[student['uid']];
                final name =
                    isAr && (student['fullNameAr'] as String? ?? '').isNotEmpty
                        ? student['fullNameAr'] as String
                        : student['fullNameFr'] as String? ?? '';
                return Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: p.card(),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 19,
                        backgroundColor: p.petrolSoft,
                        child: Text(profInitials(name),
                            style: TextStyle(
                                color: p.petrol,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: p.ink, fontWeight: FontWeight.w600)),
                            Text(
                              grade == null
                                  ? (isAr ? 'ما فماش نتيجة' : 'Aucune note')
                                  : 'TP ${grade.tp ?? '—'} · DS ${grade.ds ?? '—'} · '
                                      '${isAr ? 'امتحان' : 'Ex.'} ${grade.examen ?? '—'}'
                                      '${grade.average != null ? ' · ${isAr ? 'المعدل' : 'Moy.'} ${grade.average}' : ''}',
                              style: TextStyle(color: p.muted, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      if (grade != null)
                        ProfTag(
                          label: grade.published
                              ? (isAr ? 'منشورة' : 'Publiée')
                              : (isAr ? 'مسودّة' : 'Brouillon'),
                          bg: grade.published ? p.greenSoft : p.brassSoft,
                          fg: grade.published ? p.green : p.brass,
                        ),
                      IconButton(
                        icon: Icon(Icons.edit_outlined, color: p.petrol),
                        onPressed: () => _editGrade(student, grade, isAr),
                      ),
                    ],
                  ),
                );
              }),
        ],
      ),
    );
  }
}

/// Local file size helper kept tiny (upload sheet uses picker size).
Future<int> profFileSize(String path) async {
  try {
    return await File(path).length();
  } catch (_) {
    return 0;
  }
}
