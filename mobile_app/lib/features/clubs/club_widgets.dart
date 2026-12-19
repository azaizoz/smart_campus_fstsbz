import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/contracts/models.dart';
import '../../core/theme/app_theme.dart';

const clubCategories = ['tech', 'culture', 'sport', 'social', 'art', 'autre'];

String clubCategoryLabel(String category, bool isAr) {
  switch (category) {
    case 'tech':
      return isAr ? 'تقنية' : 'Tech';
    case 'culture':
      return isAr ? 'ثقافة' : 'Culture';
    case 'sport':
      return isAr ? 'رياضة' : 'Sport';
    case 'social':
      return isAr ? 'اجتماعي' : 'Social';
    case 'art':
      return isAr ? 'فن' : 'Art';
    default:
      return isAr ? 'أخرى' : 'Autre';
  }
}

const clubMemberRoles = [
  'president',
  'vice_president',
  'secretaire',
  'tresorier',
  'membre',
];

String clubMemberRoleLabel(String role, bool isAr) {
  switch (role) {
    case 'president':
      return isAr ? 'رئيس' : 'Président';
    case 'vice_president':
      return isAr ? 'نائب الرئيس' : 'Vice-président';
    case 'secretaire':
      return isAr ? 'كاتب عام' : 'Secrétaire';
    case 'tresorier':
      return isAr ? 'أمين مال' : 'Trésorier';
    default:
      return isAr ? 'عضو' : 'Membre';
  }
}

Widget clubMemberRoleBadge(String role, bool isAr, bool isDark) {
  // Couleurs de la maquette club admin (2026-12-18)
  final (background, foreground) = switch (role) {
    'president' => (AppColors.lime, AppColors.ink),
    'vice_president' => (AppColors.teal, Colors.white),
    'secretaire' => (AppColors.pink, AppColors.ink),
    'tresorier' => (AppColors.yellow, AppColors.ink),
    _ => isDark
        ? (const Color(0xFF3A3542), AppColors.cream)
        : (const Color(0xFFE8DFC8), AppColors.ink),
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.workspace_premium_outlined, size: 13, color: foreground),
        const SizedBox(width: 4),
        Text(
          clubMemberRoleLabel(role, isAr),
          style: TextStyle(
            color: foreground,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
  );
}

/// Decoded data-URL bytes, memoized: base64Decode in build re-decoded
/// covers on every rebuild and defeated the image cache identity.
final _dataUrlBytesCache = <String, Uint8List>{};

Uint8List? _decodeDataUrl(String url) {
  final hit = _dataUrlBytesCache.remove(url);
  if (hit != null) {
    _dataUrlBytesCache[url] = hit;
    return hit;
  }
  final comma = url.indexOf(',');
  if (comma <= 0) return null;
  try {
    final bytes = base64Decode(url.substring(comma + 1));
    _dataUrlBytesCache[url] = bytes;
    if (_dataUrlBytesCache.length > 24) {
      _dataUrlBytesCache.remove(_dataUrlBytesCache.keys.first);
    }
    return bytes;
  } catch (_) {
    return null;
  }
}

/// Club logo/cover image: https URL, uploaded data URL, or initial tile.
Widget clubImage(String url,
    {required String fallbackLabel, BoxFit fit = BoxFit.cover}) {
  // Decode at display size (capped): a 1280px cover shown in a small
  // card must not sit in RAM at full size on a weak phone.
  return LayoutBuilder(builder: (context, constraints) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 400.0;
    final cacheWidth = (w * dpr).round().clamp(96, 1080);
    if (url.startsWith('data:')) {
      final bytes = _decodeDataUrl(url);
      if (bytes != null) {
        return Image.memory(bytes, fit: fit, cacheWidth: cacheWidth);
      }
    } else if (url.startsWith('https://')) {
      return Image.network(
        url,
        fit: fit,
        cacheWidth: cacheWidth,
        errorBuilder: (_, __, ___) => _initialTile(fallbackLabel),
      );
    }
    return _initialTile(fallbackLabel);
  });
}

Widget _initialTile(String label) {
  final initial = label.trim().isEmpty ? 'C' : label.trim()[0].toUpperCase();
  return Container(
    color: AppColors.teal,
    alignment: Alignment.center,
    child: Text(
      initial,
      style: const TextStyle(
        color: AppColors.lime,
        fontSize: 28,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

/// Round profile photo for club page / edit screen. With a logo:
/// white circle, logo contained (transparent logos stay whole).
/// Without: teal circle with the initial filling it — no square tile.
Widget clubProfileAvatar(Club club, {double size = 84}) {
  if (club.logoUrl.isEmpty) {
    final initial =
        club.nameFr.trim().isEmpty ? 'C' : club.nameFr.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration:
          const BoxDecoration(color: AppColors.teal, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: AppColors.lime,
          fontSize: size * 0.42,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
  return ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Colors.white,
      padding: EdgeInsets.all(size * 0.12),
      child: clubImage(club.logoUrl,
          fallbackLabel: club.nameFr, fit: BoxFit.contain),
    ),
  );
}

Widget clubAvatar(Club club, {double size = 56}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(size / 3),
    child: SizedBox(
      width: size,
      height: size,
      child: clubImage(club.logoUrl, fallbackLabel: club.nameFr),
    ),
  );
}

/// Open an external club link in the phone browser. Returns false when the
/// link could not be opened (caller shows a friendly message).
Future<bool> openClubLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

// ---------------------------------------------------------------------------
// Club publications (« Actualités ») — preview design approved 2026-12-18.
// ---------------------------------------------------------------------------

const clubPublicationTypes = ['evenement', 'recrutement', 'annonce'];

String clubPublicationTypeLabel(String type, bool isAr) {
  switch (type) {
    case 'evenement':
      return isAr ? 'فعالية' : 'Événement';
    case 'recrutement':
      return isAr ? 'انتداب' : 'Recrutement';
    default:
      return isAr ? 'إعلان' : 'Annonce';
  }
}

Widget clubPublicationTypeBadge(String type, bool isAr, bool isDark) {
  final (background, foreground) = switch (type) {
    'evenement' => isDark
        ? (const Color(0xFF2A3A12), AppColors.lime)
        : (const Color(0xFFE7F6C9), const Color(0xFF4D7C0F)),
    'recrutement' => isDark
        ? (const Color(0xFF17394A), AppColors.tealLight)
        : (const Color(0xFFD9EAF5), AppColors.teal),
    _ => isDark
        ? (const Color(0xFF4A2438), AppColors.pink)
        : (const Color(0xFFF9DCEB), const Color(0xFFB83A78)),
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      clubPublicationTypeLabel(type, isAr),
      style: TextStyle(
        color: foreground,
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

/// « il y a 2 h » / « قبل ساعتين » style relative time.
String clubPublicationTimeLabel(String? iso, bool isAr) {
  final date = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (date == null) return '';
  final diff = DateTime.now().difference(date);
  if (diff.inMinutes < 1) return isAr ? 'توّا' : "à l'instant";
  if (diff.inMinutes < 60) {
    return isAr
        ? 'قبل ${diff.inMinutes} دقيقة'
        : 'il y a ${diff.inMinutes} min';
  }
  if (diff.inHours < 24) {
    return isAr ? 'قبل ${diff.inHours} ساعة' : 'il y a ${diff.inHours} h';
  }
  if (diff.inDays < 7) {
    return isAr ? 'قبل ${diff.inDays} يوم' : 'il y a ${diff.inDays} j';
  }
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year}';
}

/// Round club avatar from a publication's joined club fields.
Widget clubPublicationAvatar(ClubPublication pub, {double size = 44}) {
  if (pub.clubLogoUrl.isEmpty) {
    final initial = pub.clubNameFr.trim().isEmpty
        ? 'C'
        : pub.clubNameFr.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration:
          const BoxDecoration(color: AppColors.teal, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: AppColors.lime,
          fontSize: size * 0.42,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
  return ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Colors.white,
      padding: EdgeInsets.all(size * 0.12),
      child: clubImage(pub.clubLogoUrl,
          fallbackLabel: pub.clubNameFr, fit: BoxFit.contain),
    ),
  );
}

/// One Actualités feed card, exactly like the approved preview:
/// club avatar + name + relative time, type badge, title, text,
/// optional photo, event date/lieu, « Voir le club » footer.
class ClubPublicationCard extends StatelessWidget {
  final ClubPublication publication;
  final bool isAr;
  final VoidCallback? onTap;
  final VoidCallback? onViewClub;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ClubPublicationCard({
    super.key,
    required this.publication,
    required this.isAr,
    this.onTap,
    this.onViewClub,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    final pub = publication;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  clubPublicationAvatar(pub),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pub.clubName(isAr),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          clubPublicationTimeLabel(pub.createdAt, isAr),
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  clubPublicationTypeBadge(pub.type, isAr, isDark),
                  if (onEdit != null || onDelete != null)
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert,
                          size: 20, color: AppColors.muted),
                      onSelected: (value) {
                        if (value == 'edit') onEdit?.call();
                        if (value == 'delete') onDelete?.call();
                      },
                      itemBuilder: (context) => [
                        if (onEdit != null)
                          PopupMenuItem(
                            value: 'edit',
                            child: Text(isAr ? 'عدّل' : 'Modifier'),
                          ),
                        if (onDelete != null)
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(isAr ? 'امسح' : 'Supprimer'),
                          ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                pub.title,
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                pub.body,
                style: TextStyle(color: textColor, height: 1.45, fontSize: 14),
              ),
              if (pub.imageUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: clubImage(pub.imageUrl, fallbackLabel: pub.title),
                  ),
                ),
              ],
              if ((pub.eventDate != null && pub.eventDate!.isNotEmpty) ||
                  (pub.lieu != null && pub.lieu!.isNotEmpty)) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    if (pub.eventDate != null && pub.eventDate!.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.event_outlined,
                              size: 17, color: AppColors.teal),
                          const SizedBox(width: 5),
                          Text(pub.eventDate!,
                              style: TextStyle(color: textColor, fontSize: 13)),
                        ],
                      ),
                    if (pub.lieu != null && pub.lieu!.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.place_outlined,
                              size: 17, color: AppColors.teal),
                          const SizedBox(width: 5),
                          Text(pub.lieu!,
                              style: TextStyle(color: textColor, fontSize: 13)),
                        ],
                      ),
                  ],
                ),
              ],
              if (onViewClub != null) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: borderColor),
                const SizedBox(height: 10),
                InkWell(
                  onTap: onViewClub,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isAr ? 'شوف النادي' : 'Voir le club',
                        style: const TextStyle(
                          color: AppColors.teal,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        isAr ? Icons.arrow_back : Icons.arrow_forward,
                        size: 16,
                        color: AppColors.teal,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
