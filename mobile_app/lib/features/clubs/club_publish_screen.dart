import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../core/contracts/models.dart';
import '../../core/widgets/app_animations.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import 'club_widgets.dart';
import 'clubs_provider.dart';

/// « Publier » — club_admin publishes news for their club, exactly like
/// the approved preview: type chips (Événement / Recrutement / Annonce),
/// Titre, Description, optional photo, date + lieu for an événement,
/// lime Publier button, notification note. Also used to edit a post.
class ClubPublishScreen extends ConsumerStatefulWidget {
  final String clubId;
  final String? publicationId;

  const ClubPublishScreen({
    super.key,
    required this.clubId,
    this.publicationId,
  });

  @override
  ConsumerState<ClubPublishScreen> createState() => _ClubPublishScreenState();
}

class _ClubPublishScreenState extends ConsumerState<ClubPublishScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _lieu = TextEditingController();
  String _type = 'evenement';
  String? _eventDate;
  String _existingImageUrl = '';
  Uint8List? _pickedBytes;
  bool _imageRemoved = false;
  bool _loaded = false;
  bool _saving = false;

  bool get _isEdit => widget.publicationId != null;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _lieu.dispose();
    super.dispose();
  }

  void _fillFrom(ClubPublication pub) {
    if (_loaded) return;
    _loaded = true;
    _type = clubPublicationTypes.contains(pub.type) ? pub.type : 'annonce';
    _title.text = pub.title;
    _body.text = pub.body;
    _lieu.text = pub.lieu ?? '';
    _eventDate = pub.eventDate;
    _existingImageUrl = pub.imageUrl;
  }

  void _snack(String msg) {
    showAppToast(context, msg);
  }

  /// Sniff the real image type from magic bytes (the picker re-encodes
  /// to JPEG but keeps the original file name, so the extension lies).
  String? _sniffType(Uint8List b) {
    if (b.length >= 2 && b[0] == 0xff && b[1] == 0xd8) return 'image/jpeg';
    if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length >= 12 &&
        String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }

  /// Guarantee the photo fits the server cap (600 KB decoded).
  Uint8List? _prepare(Uint8List bytes) {
    const cap = 550000;
    if (_sniffType(bytes) != null && bytes.length <= cap) return bytes;
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var width = 1280;
    for (final quality in [78, 65, 52, 40]) {
      final resized = decoded.width > width
          ? img.copyResize(decoded, width: width)
          : decoded;
      final jpg = img.encodeJpg(resized, quality: quality);
      if (jpg.length <= cap) return jpg;
      width = (width * 0.75).round();
    }
    return img.encodeJpg(img.copyResize(decoded, width: 480), quality: 40);
  }

  Future<void> _pickPhoto(bool isAr) async {
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1200,
        imageQuality: 85,
      );
    } catch (_) {
      if (mounted) {
        _snack(isAr
            ? 'ما نجمناش نفتحو الصور، عاود حاول'
            : "Impossible d'ouvrir la galerie, réessaie");
      }
      return;
    }
    if (picked == null) return;
    try {
      final prepared = _prepare(await picked.readAsBytes());
      if (prepared == null) {
        if (mounted) {
          _snack(isAr
              ? 'الصورة هذي ما تتقراش، جرّب صورة أخرى'
              : 'Image illisible, choisis une autre image');
        }
        return;
      }
      setState(() {
        _pickedBytes = prepared;
        _imageRemoved = false;
      });
    } catch (_) {
      if (mounted) {
        _snack(isAr
            ? 'صارت مشكلة في الصورة، عاود حاول'
            : "Échec de l'image, réessaie");
      }
    }
  }

  Future<void> _pickDate(bool isAr) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (picked == null) return;
    String two(int v) => v.toString().padLeft(2, '0');
    setState(() =>
        _eventDate = '${two(picked.day)}/${two(picked.month)}/${picked.year}');
  }

  Future<void> _publish(bool isAr) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final fields = <String, dynamic>{
      'type': _type,
      'title': _title.text.trim(),
      'body': _body.text.trim(),
      'eventDate': _type == 'evenement' ? _eventDate : null,
      'lieu': _type == 'evenement' && _lieu.text.trim().isNotEmpty
          ? _lieu.text.trim()
          : null,
    };
    if (_pickedBytes != null) {
      final type = _sniffType(_pickedBytes!) ?? 'image/jpeg';
      fields['imageUrl'] = 'data:$type;base64,${base64Encode(_pickedBytes!)}';
    } else if (_isEdit && _imageRemoved) {
      fields['imageUrl'] = '';
    }
    final notifier = ref.read(publicationsProvider.notifier);
    final err = _isEdit
        ? await notifier.updatePublication(
            widget.clubId, widget.publicationId!, fields)
        : await notifier.createPublication(widget.clubId, fields);
    if (!mounted) return;
    setState(() => _saving = false);
    if (err == null) {
      _snack(_isEdit
          ? (isAr ? 'تحدّث المنشور' : 'Publication mise à jour')
          : (isAr
              ? 'تنشر! وصلت notification للطلبة والأساتذة'
              : 'Publié ! Les étudiants et professeurs sont notifiés'));
      context.pop();
    } else {
      _snack(isAr
          ? 'صارت مشكلة، تحقق من الـ connexion وعاود'
          : 'Une erreur est survenue, vérifie la connexion et réessaie');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    if (_isEdit) {
      final pub =
          ref.watch(publicationsProvider.notifier).byId(widget.publicationId!);
      if (pub != null) _fillFrom(pub);
    }

    InputDecoration fieldDecoration(String hint) => InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: cardColor,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: borderColor),
          ),
        );

    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            text,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        );

    final hasPhoto = _pickedBytes != null ||
        (_existingImageUrl.isNotEmpty && !_imageRemoved);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit
            ? (isAr ? 'عدّل المنشور' : 'Modifier la publication')
            : (isAr ? 'انشر' : 'Publier')),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            label(isAr ? 'النوع' : 'Type'),
            Wrap(
              spacing: 8,
              children: [
                for (final type in clubPublicationTypes)
                  ChoiceChip(
                    label: Text(clubPublicationTypeLabel(type, isAr)),
                    selected: _type == type,
                    onSelected: (_) => setState(() => _type = type),
                    selectedColor: AppColors.teal,
                    labelStyle: TextStyle(
                      color: _type == type ? Colors.white : textColor,
                      fontWeight: FontWeight.bold,
                    ),
                    backgroundColor: cardColor,
                    side: BorderSide(
                        color: _type == type ? AppColors.teal : borderColor),
                    showCheckmark: false,
                  ),
              ],
            ),
            const SizedBox(height: 20),
            label(isAr ? 'العنوان' : 'Titre'),
            TextFormField(
              controller: _title,
              maxLength: 160,
              decoration: fieldDecoration(isAr
                  ? 'مثال: HackSprint FSTSBZ نهار السبت'
                  : 'Ex. HackSprint FSTSBZ ce samedi'),
              validator: (v) => (v ?? '').trim().isEmpty
                  ? (isAr ? 'لازم عنوان' : 'Le titre est obligatoire')
                  : null,
            ),
            const SizedBox(height: 8),
            label(isAr ? 'النص' : 'Description'),
            TextFormField(
              controller: _body,
              maxLength: 3000,
              minLines: 4,
              maxLines: 8,
              decoration: fieldDecoration(isAr
                  ? 'اكتب تفاصيل المنشور...'
                  : 'Décris ton événement, ton recrutement...'),
              validator: (v) => (v ?? '').trim().isEmpty
                  ? (isAr ? 'لازم نص' : 'La description est obligatoire')
                  : null,
            ),
            const SizedBox(height: 8),
            label(isAr ? 'تصويرة (اختيارية)' : 'Photo (optionnelle)'),
            if (hasPhoto)
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: _pickedBytes != null
                          ? Image.memory(_pickedBytes!, fit: BoxFit.cover)
                          : clubImage(_existingImageUrl,
                              fallbackLabel: _title.text),
                    ),
                  ),
                  PositionedDirectional(
                    top: 8,
                    end: 8,
                    child: IconButton.filled(
                      onPressed: () => setState(() {
                        _pickedBytes = null;
                        _imageRemoved = true;
                      }),
                      icon: const Icon(Icons.close, size: 18),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.ink,
                        foregroundColor: AppColors.cream,
                      ),
                    ),
                  ),
                ],
              )
            else
              InkWell(
                onTap: () => _pickPhoto(isAr),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  height: 110,
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor, width: 1.5),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add_photo_alternate_outlined,
                          size: 30, color: AppColors.teal),
                      const SizedBox(height: 6),
                      Text(
                        isAr ? 'زيد تصويرة' : 'Ajouter une photo',
                        style: const TextStyle(
                          color: AppColors.teal,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_type == 'evenement') ...[
              const SizedBox(height: 20),
              label(isAr ? 'التاريخ والمكان' : 'Date et lieu'),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(isAr),
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _eventDate ??
                            (isAr ? 'اختار التاريخ' : 'Choisir la date'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        side: BorderSide(color: borderColor),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _lieu,
                      maxLength: 160,
                      decoration: fieldDecoration(
                          isAr ? 'المكان' : 'Lieu (ex. Amphi A)'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 26),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _publish(isAr),
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.ink),
                      )
                    : const Icon(Icons.send_outlined),
                label: Text(_isEdit
                    ? (isAr ? 'احفظ' : 'Enregistrer')
                    : (isAr ? 'انشر' : 'Publier')),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.lime,
                  foregroundColor: AppColors.ink,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
            if (!_isEdit) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.notifications_outlined,
                      size: 16, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isAr
                          ? 'باش توصل notification للطلبة والأساتذة الكل'
                          : 'Une notification sera envoyée à tous les étudiants et professeurs',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
