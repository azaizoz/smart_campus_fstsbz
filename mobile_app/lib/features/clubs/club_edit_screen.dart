import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../core/contracts/models.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import 'club_widgets.dart';
import 'clubs_provider.dart';

/// « Modifier mon club » — club_admin edits only their own club page:
/// cover + profile photo uploads, name, category, descriptions, links,
/// join link, active toggle. Backend enforces ownership (403 otherwise).
class ClubEditScreen extends ConsumerStatefulWidget {
  final String clubId;
  const ClubEditScreen({super.key, required this.clubId});

  @override
  ConsumerState<ClubEditScreen> createState() => _ClubEditScreenState();
}

class _ClubEditScreenState extends ConsumerState<ClubEditScreen> {
  final _form = GlobalKey<FormState>();
  final _nameFr = TextEditingController();
  final _nameAr = TextEditingController();
  final _shortDesc = TextEditingController();
  final _longDesc = TextEditingController();
  final _website = TextEditingController();
  final _facebook = TextEditingController();
  final _instagram = TextEditingController();
  final _email = TextEditingController();
  final _joinUrl = TextEditingController();
  String _category = 'tech';
  bool _isActive = true;
  bool _loaded = false;
  bool _saving = false;
  bool _uploading = false;

  @override
  void dispose() {
    for (final c in [
      _nameFr,
      _nameAr,
      _shortDesc,
      _longDesc,
      _website,
      _facebook,
      _instagram,
      _email,
      _joinUrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fillFrom(Club club) {
    if (_loaded) return;
    _loaded = true;
    _nameFr.text = club.nameFr;
    _nameAr.text = club.nameAr;
    _shortDesc.text = club.shortDescription;
    _longDesc.text = club.longDescription;
    _website.text = club.websiteUrl;
    _facebook.text = club.facebookUrl;
    _instagram.text = club.instagramUrl;
    _email.text = club.contactEmail;
    _joinUrl.text = club.joinUrl;
    _category =
        clubCategories.contains(club.category) ? club.category : 'autre';
    _isActive = club.isActive;
  }

  String? _urlValidator(String? v, bool isAr) {
    final value = (v ?? '').trim();
    if (value.isEmpty) return null;
    if (!value.startsWith('https://')) {
      return isAr ? 'لازم يبدا بـ https://' : 'Doit commencer par https://';
    }
    return null;
  }

  /// Sniff the real image type from magic bytes. The picker re-encodes
  /// to JPEG but keeps the original file name, so the extension lies.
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

  /// Guarantee the upload fits the server cap: decode, resize and
  /// re-encode as JPEG with decreasing quality/size until small enough.
  /// Returns null only if the file is not a decodable image.
  (Uint8List, String)? _prepare(Uint8List bytes, String kind) {
    const cap = 550000;
    final type = _sniffType(bytes);
    if (type != null && bytes.length <= cap) return (bytes, type);
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var width = kind == 'cover' ? 1280 : 640;
    for (final quality in [78, 65, 52, 40]) {
      final resized = decoded.width > width
          ? img.copyResize(decoded, width: width)
          : decoded;
      final jpg = img.encodeJpg(resized, quality: quality);
      if (jpg.length <= cap) return (jpg, 'image/jpeg');
      width = (width * 0.75).round();
    }
    final small = img.copyResize(decoded, width: 480);
    return (img.encodeJpg(small, quality: 40), 'image/jpeg');
  }

  Future<void> _pickImage(Club club, String kind, bool isAr) async {
    final picker = ImagePicker();
    XFile? picked;
    try {
      picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: kind == 'cover' ? 1600 : 800,
        maxHeight: kind == 'cover' ? 900 : 800,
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
    setState(() => _uploading = true);
    try {
      final raw = await picked.readAsBytes();
      final prepared = _prepare(raw, kind);
      if (prepared == null) {
        if (mounted) {
          _snack(isAr
              ? 'الصورة هذي ما تتقراش، جرّب صورة أخرى'
              : 'Image illisible, choisis une autre image');
        }
        return;
      }
      final (bytes, contentType) = prepared;
      final err = await ref.read(clubsProvider.notifier).uploadClubImage(
            club.id,
            kind,
            contentType,
            base64Encode(bytes),
          );
      if (mounted) {
        _snack(err == null
            ? (isAr ? 'تحدّثت الصورة' : 'Image mise à jour')
            : (isAr
                ? 'صارت مشكلة في الرفع، تحقق من الـ connexion وعاود'
                : "Échec de l'envoi, vérifie la connexion et réessaie"));
      }
    } catch (_) {
      if (mounted) {
        _snack(isAr
            ? 'صارت مشكلة في الرفع، عاود حاول'
            : "Échec de l'envoi de l'image, réessaie");
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save(Club club, bool isAr) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final err = await ref.read(clubsProvider.notifier).updateClub(club.id, {
      'nameFr': _nameFr.text.trim(),
      'nameAr': _nameAr.text.trim().isEmpty
          ? _nameFr.text.trim()
          : _nameAr.text.trim(),
      'category': _category,
      'shortDescription': _shortDesc.text.trim(),
      'longDescription': _longDesc.text.trim(),
      'descriptionFr': _shortDesc.text.trim(),
      'websiteUrl': _website.text.trim(),
      'facebookUrl': _facebook.text.trim(),
      'instagramUrl': _instagram.text.trim(),
      'contactEmail': _email.text.trim(),
      'joinUrl': _joinUrl.text.trim(),
      'isActive': _isActive,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (err == null) {
      _snack(isAr ? 'تسجّلت التعديلات' : 'Modifications enregistrées');
      context.pop();
    } else {
      _snack(
          isAr ? 'صارت مشكلة، عاود حاول' : 'Une erreur est survenue, réessaie');
    }
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(clubsProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    Club? club;
    for (final c in state.clubs) {
      if (c.id == widget.clubId) club = c;
    }
    if (club == null) {
      return Scaffold(
        appBar: AppBar(title: Text(isAr ? 'عدّل ناديّ' : 'Modifier mon club')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final c = club;
    _fillFrom(c);

    InputDecoration deco(String label, {String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        );

    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'عدّل ناديّ' : 'Modifier mon club')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            // Cover + profile with upload buttons
            Stack(
              clipBehavior: Clip.none,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 40),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: SizedBox(
                      height: 150,
                      width: double.infinity,
                      child: c.coverUrl.isNotEmpty
                          ? clubImage(c.coverUrl, fallbackLabel: c.nameFr)
                          : Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [AppColors.teal, Color(0xFF0F4C68)],
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  end: 12,
                  bottom: 52,
                  child: FilledButton.icon(
                    onPressed:
                        _uploading ? null : () => _pickImage(c, 'cover', isAr),
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(isAr ? 'الغلاف' : 'Couverture'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.ink,
                      foregroundColor: AppColors.cream,
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: 16,
                  bottom: 0,
                  child: Stack(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: isDark ? AppColors.ink : AppColors.cream,
                              width: 4),
                        ),
                        child: InkWell(
                          onTap: _uploading
                              ? null
                              : () => _pickImage(c, 'logo', isAr),
                          customBorder: const CircleBorder(),
                          child: clubProfileAvatar(c, size: 76),
                        ),
                      ),
                      PositionedDirectional(
                        end: -4,
                        bottom: -4,
                        child: IconButton.filled(
                          onPressed: _uploading
                              ? null
                              : () => _pickImage(c, 'logo', isAr),
                          icon:
                              const Icon(Icons.photo_camera_outlined, size: 18),
                          style: IconButton.styleFrom(
                              backgroundColor: AppColors.teal,
                              foregroundColor: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_uploading) const LinearProgressIndicator(),
            const SizedBox(height: 8),
            TextFormField(
              controller: _nameFr,
              decoration: deco(isAr ? 'اسم النادي' : 'Nom du club'),
              validator: (v) => (v ?? '').trim().isEmpty
                  ? (isAr ? 'الاسم لازم' : 'Nom requis')
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameAr,
              decoration: deco(isAr ? 'الاسم بالعربية' : 'Nom en arabe'),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: deco(isAr ? 'الصنف' : 'Catégorie'),
              items: [
                for (final cat in clubCategories)
                  DropdownMenuItem(
                      value: cat, child: Text(clubCategoryLabel(cat, isAr))),
              ],
              onChanged: (v) => setState(() => _category = v ?? 'autre'),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _shortDesc,
              decoration: deco(isAr ? 'وصف قصير' : 'Description courte'),
              maxLines: 2,
              maxLength: 300,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _longDesc,
              decoration: deco(isAr ? 'حول النادي' : 'À propos'),
              maxLines: 5,
              maxLength: 3000,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _joinUrl,
              decoration: deco(isAr ? 'رابط الانضمام' : 'Lien Rejoindre',
                  hint: 'https://...'),
              keyboardType: TextInputType.url,
              validator: (v) => _urlValidator(v, isAr),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _website,
              decoration:
                  deco(isAr ? 'الموقع' : 'Site web', hint: 'https://...'),
              keyboardType: TextInputType.url,
              validator: (v) => _urlValidator(v, isAr),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _facebook,
              decoration: deco('Facebook', hint: 'https://...'),
              keyboardType: TextInputType.url,
              validator: (v) => _urlValidator(v, isAr),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _instagram,
              decoration: deco('Instagram', hint: 'https://...'),
              keyboardType: TextInputType.url,
              validator: (v) => _urlValidator(v, isAr),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _email,
              decoration: deco('Email'),
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                final value = (v ?? '').trim();
                if (value.isEmpty) return null;
                return value.contains('@') && value.contains('.')
                    ? null
                    : (isAr ? 'Email غير صحيح' : 'Email invalide');
              },
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(isAr ? 'النادي نشط' : 'Club actif',
                  style: TextStyle(color: textColor)),
              subtitle: Text(isAr
                  ? 'كان مطفي، النادي ما يظهرش للطلبة والأساتذة'
                  : 'Si désactivé, le club est masqué pour les étudiants et professeurs'),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _save(c, isAr),
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: Text(isAr ? 'سجّل' : 'Enregistrer'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
