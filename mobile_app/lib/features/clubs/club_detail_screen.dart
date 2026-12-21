import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/contracts/models.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/app_animations.dart';
import '../auth/auth_provider.dart';
import 'club_widgets.dart';
import 'clubs_provider.dart';

/// Club page: cover banner, round profile photo, À propos, Activités,
/// Contact links, external Rejoindre + internal Mon Campus join/leave.
/// The club_admin of this club also gets « Modifier mon club » + members.
class ClubDetailScreen extends ConsumerWidget {
  final String clubId;
  const ClubDetailScreen({super.key, required this.clubId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(clubsProvider);
    final publicationsState = ref.watch(publicationsProvider);
    final profile = ref.watch(authProvider).profile;
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    Club? club;
    for (final c in state.clubs) {
      if (c.id == clubId) club = c;
    }
    if (club == null) {
      return Scaffold(
        appBar: AppBar(title: Text(isAr ? 'النادي' : 'Club')),
        body: state.loading
            ? const Center(child: CircularProgressIndicator())
            : LoadErrorView(
                onRetry: () => ref.read(clubsProvider.notifier).loadClubs()),
      );
    }
    final c = club;
    final isOwn = profile?.clubId == c.id;
    final canJoin = profile?.role == 'student' || profile?.role == 'professor';

    void snack(String msg) => showAppToast(context, msg);

    Future<void> openExternal(String url) async {
      if (!ref.read(connectivityProvider)) {
        snack(isAr
            ? 'لازم connexion باش تفتح موقع النادي'
            : 'Il faut une connexion pour ouvrir le site du club');
        return;
      }
      final ok = await openClubLink(url);
      if (!ok)
        snack(isAr ? 'ما نجمناش نفتحو الرابط' : "Impossible d'ouvrir le lien");
    }

    Future<void> toggleMembership() async {
      final notifier = ref.read(clubsProvider.notifier);
      final err = c.isMember
          ? await notifier.leaveClub(c.id)
          : await notifier.joinClub(c.id);
      if (err != null) {
        snack(isAr
            ? 'صارت مشكلة، عاود حاول'
            : 'Une erreur est survenue, réessaie');
      }
    }

    final links = <(IconData, String, String)>[
      if (c.websiteUrl.isNotEmpty)
        (Icons.language, isAr ? 'الموقع' : 'Site web', c.websiteUrl),
      if (c.facebookUrl.isNotEmpty) (Icons.facebook, 'Facebook', c.facebookUrl),
      if (c.instagramUrl.isNotEmpty)
        (Icons.camera_alt_outlined, 'Instagram', c.instagramUrl),
      if (c.contactEmail.isNotEmpty)
        (Icons.mail_outline, 'Email', 'mailto:${c.contactEmail}'),
    ];

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 190,
            pinned: true,
            backgroundColor: AppColors.teal,
            flexibleSpace: FlexibleSpaceBar(
              background: c.coverUrl.isNotEmpty
                  ? clubImage(c.coverUrl, fallbackLabel: c.nameFr)
                  : Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [AppColors.teal, Color(0xFF0F4C68)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  Transform.translate(
                    offset: const Offset(0, 0),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: isDark ? AppColors.ink : AppColors.cream,
                            width: 4),
                      ),
                      child: Hero(
                        tag: 'club-avatar-${c.id}',
                        child: clubProfileAvatar(c, size: 84),
                      ),
                    ),
                  ),
                  Transform.translate(
                    offset: const Offset(0, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name(isAr),
                            style: TextStyle(
                                color: textColor,
                                fontSize: 24,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF17394A)
                                    : const Color(0xFFD9EAF5),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(clubCategoryLabel(c.category, isAr),
                                  style: TextStyle(
                                      color: isDark
                                          ? AppColors.tealLight
                                          : AppColors.teal,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 10),
                            const Icon(Icons.people_outline,
                                size: 18, color: AppColors.muted),
                            const SizedBox(width: 4),
                            Text(
                              isAr
                                  ? '${c.memberCount} عضو في Mon Campus'
                                  : '${c.memberCount} membres sur Mon Campus',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 13),
                            ),
                          ],
                        ),
                        if (isOwn) ...[
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () =>
                                  context.push('/clubs/${c.id}/publish'),
                              icon: const Icon(Icons.send_outlined),
                              label: Text(isAr ? 'انشر' : 'Publier'),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.lime,
                                foregroundColor: AppColors.ink,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                textStyle: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () =>
                                      context.push('/clubs/${c.id}/edit'),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: Text(isAr
                                      ? 'عدّل ناديّ'
                                      : 'Modifier mon club'),
                                  style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.teal,
                                      foregroundColor: Colors.white),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _showMembers(context, ref, c, isAr),
                                  icon: const Icon(Icons.people_outline),
                                  label: Text(isAr ? 'الأعضاء' : 'Membres'),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (c.displayLong.isNotEmpty) ...[
                          const SizedBox(height: 22),
                          _sectionTitle(
                              isAr ? 'حول النادي' : 'À propos', textColor),
                          const SizedBox(height: 8),
                          Text(c.displayLong,
                              style: TextStyle(color: textColor, height: 1.45)),
                        ],
                        if (c.activities.isNotEmpty) ...[
                          const SizedBox(height: 22),
                          _sectionTitle(
                              isAr ? 'الأنشطة' : 'Activités', textColor),
                          const SizedBox(height: 8),
                          for (final a in c.activities)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: borderColor),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.event_outlined,
                                      color: AppColors.teal),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(a.title,
                                        style: TextStyle(color: textColor)),
                                  ),
                                  if (a.date != null && a.date!.isNotEmpty)
                                    Text(a.date!,
                                        style: const TextStyle(
                                            color: AppColors.muted,
                                            fontSize: 12)),
                                ],
                              ),
                            ),
                        ],
                        if (links.isNotEmpty) ...[
                          const SizedBox(height: 22),
                          _sectionTitle('Contact', textColor),
                          const SizedBox(height: 8),
                          for (final (icon, label, url) in links)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: borderColor),
                              ),
                              child: ListTile(
                                leading: Icon(icon, color: AppColors.teal),
                                title: Text(label,
                                    style: TextStyle(color: textColor)),
                                subtitle: Text(
                                  url.replaceFirst('mailto:', ''),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12),
                                ),
                                trailing: const Icon(Icons.open_in_new,
                                    size: 18, color: AppColors.muted),
                                onTap: () => openExternal(url),
                              ),
                            ),
                        ],
                        // Publications du club (« Actualités »)
                        ...[
                          const SizedBox(height: 22),
                          _sectionTitle(
                              isAr ? 'أخبار النادي' : 'Actualités du club',
                              textColor),
                          const SizedBox(height: 10),
                          if (publicationsState.publications
                              .where((pub) => pub.clubId == c.id)
                              .isEmpty)
                            Text(
                              isAr
                                  ? 'ما فماش منشورات بعد'
                                  : 'Aucune publication pour le moment',
                              style: const TextStyle(color: AppColors.muted),
                            )
                          else
                            for (final pub in publicationsState.publications
                                .where((pub) => pub.clubId == c.id))
                              ClubPublicationCard(
                                publication: pub,
                                isAr: isAr,
                                onTap: () => context
                                    .push('/clubs/publications/${pub.id}'),
                                onEdit: (isOwn || profile?.role == 'admin')
                                    ? () => context.push(
                                        '/clubs/${pub.clubId}/publish/${pub.id}')
                                    : null,
                                onDelete: (isOwn || profile?.role == 'admin')
                                    ? () => _confirmDeletePublication(
                                        context, ref, pub, isAr)
                                    : null,
                              ),
                        ],
                        const SizedBox(height: 26),
                        if (c.joinUrl.isNotEmpty)
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () => openExternal(c.joinUrl),
                              icon: const Icon(Icons.open_in_new),
                              label: Text(isAr ? 'انضم' : 'Rejoindre'),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.teal,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                              ),
                            ),
                          ),
                        if (canJoin) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: toggleMembership,
                              icon: Icon(c.isMember
                                  ? Icons.check_circle_outline
                                  : Icons.person_add_outlined),
                              label: Text(c.isMember
                                  ? (isAr
                                      ? 'عضو في Mon Campus — اخرج'
                                      : 'Membre sur Mon Campus — Quitter')
                                  : (isAr
                                      ? 'انضم في Mon Campus'
                                      : 'Rejoindre sur Mon Campus')),
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String label, Color textColor) {
    return Text(label,
        style: TextStyle(
            color: textColor, fontSize: 18, fontWeight: FontWeight.bold));
  }

  Future<void> _confirmDeletePublication(BuildContext context, WidgetRef ref,
      ClubPublication pub, bool isAr) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'مسح المنشور' : 'Supprimer la publication'),
        content: Text(isAr
            ? 'متأكد تحب تمسح المنشور هذا؟'
            : 'Tu es sûr de vouloir supprimer cette publication ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.pink,
              foregroundColor: Colors.white,
            ),
            child: Text(isAr ? 'امسح' : 'Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;
    final err = await ref
        .read(publicationsProvider.notifier)
        .deletePublication(pub.clubId, pub.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err == null
          ? (isAr ? 'تمسح المنشور' : 'Publication supprimée')
          : (isAr
              ? 'صارت مشكلة، عاود حاول'
              : 'Une erreur est survenue, réessaie')),
    ));
  }

  Future<void> _showMembers(
      BuildContext context, WidgetRef ref, Club club, bool isAr) async {
    List<Map<String, dynamic>> members = [];
    try {
      members = await ref.read(clubsProvider.notifier).fetchMembers(club.id);
    } catch (_) {
      members = [];
    }
    if (!context.mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr
                    ? 'الأعضاء (${members.length})'
                    : 'Membres (${members.length})',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (members.isEmpty)
                Text(isAr
                    ? 'ما فماش أعضاء بعد في Mon Campus'
                    : 'Aucun membre sur Mon Campus pour le moment')
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final m in members)
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.teal,
                            foregroundColor: AppColors.lime,
                            child: Text(
                              (((isAr ? m['fullNameAr'] : m['fullNameFr'])
                                              as String? ??
                                          '')
                                      .trim()
                                      .isEmpty
                                  ? '?'
                                  : ((isAr ? m['fullNameAr'] : m['fullNameFr'])
                                          as String)
                                      .trim()[0]
                                      .toUpperCase()),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          title: Text(
                            ((isAr ? m['fullNameAr'] : m['fullNameFr'])
                                            as String? ??
                                        '')
                                    .trim()
                                    .isNotEmpty
                                ? ((isAr ? m['fullNameAr'] : m['fullNameFr'])
                                    as String)
                                : (m['fullNameFr'] as String? ?? ''),
                          ),
                          subtitle: Text(
                            (m['groupCode'] as String?)
                                    ?.replaceAll('-', ' · ') ??
                                (m['role'] == 'professor'
                                    ? (isAr ? 'أستاذ' : 'Professeur')
                                    : (isAr ? 'طالب' : 'Étudiant')),
                          ),
                          trailing: clubMemberRoleBadge(
                            m['memberRole'] as String? ?? 'membre',
                            isAr,
                            Theme.of(ctx).brightness == Brightness.dark,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
