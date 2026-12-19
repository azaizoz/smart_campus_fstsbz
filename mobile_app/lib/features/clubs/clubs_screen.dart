import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/contracts/models.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../../core/widgets/load_error_view.dart';
import '../auth/auth_provider.dart';
import 'club_widgets.dart';
import 'clubs_provider.dart';

/// Clubs directory: search + category filters + cards. « Rejoindre » opens
/// the club's external link; without a link it joins inside Mon Campus.
/// Professors can join too; a club_admin lands on their own club.
class ClubsScreen extends ConsumerStatefulWidget {
  final int initialTab;
  const ClubsScreen({super.key, this.initialTab = 0});

  @override
  ConsumerState<ClubsScreen> createState() => _ClubsScreenState();
}

class _ClubsScreenState extends ConsumerState<ClubsScreen> {
  String _query = '';
  String _category = '';
  late int _tab = widget.initialTab; // 0 = Clubs, 1 = Actualités

  Future<void> _onJoinPressed(Club club, bool isAr) async {
    final online = ref.read(connectivityProvider);
    if (club.joinUrl.isNotEmpty) {
      if (!online) {
        _snack(isAr
            ? 'لازم connexion باش تفتح موقع النادي'
            : 'Il faut une connexion pour ouvrir le site du club');
        return;
      }
      final ok = await openClubLink(club.joinUrl);
      if (!ok && mounted) {
        _snack(isAr ? 'ما نجمناش نفتحو الرابط' : "Impossible d'ouvrir le lien");
      }
      return;
    }
    final err = await ref.read(clubsProvider.notifier).joinClub(club.id);
    if (err != null && mounted) {
      _snack(
          isAr ? 'صارت مشكلة، عاود حاول' : 'Une erreur est survenue, réessaie');
    }
  }

  Future<void> _confirmLogout(bool isAr) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'تسجيل الخروج' : 'Se déconnecter'),
        content: Text(isAr
            ? 'سيتم حذف البيانات المخزنة على هذا الهاتف.'
            : 'Les données enregistrées sur ce téléphone seront supprimées.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'خروج' : 'Déconnexion'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      ref.read(authProvider.notifier).signOut();
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmDeletePublication(ClubPublication pub, bool isAr) async {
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
    if (confirm != true) return;
    final err = await ref
        .read(publicationsProvider.notifier)
        .deletePublication(pub.clubId, pub.id);
    if (!mounted) return;
    _snack(err == null
        ? (isAr ? 'تمسح المنشور' : 'Publication supprimée')
        : (isAr
            ? 'صارت مشكلة، عاود حاول'
            : 'Une erreur est survenue, réessaie'));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(clubsProvider);
    final publicationsState = ref.watch(publicationsProvider);
    final profile = ref.watch(authProvider).profile;
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF26262A) : const Color(0xFFE4E5E8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    var clubs = state.clubs.where((c) {
      if (_category.isNotEmpty && c.category != _category) return false;
      if (_query.isNotEmpty) {
        final hay = '${c.nameFr} ${c.nameAr} ${c.displayShort}'.toLowerCase();
        if (!hay.contains(_query.toLowerCase())) return false;
      }
      return true;
    }).toList();
    // Member clubs (and the club_admin's own club) first.
    clubs.sort((a, b) {
      final aOwn = profile?.clubId == a.id ? 1 : 0;
      final bOwn = profile?.clubId == b.id ? 1 : 0;
      return (bOwn - aOwn) * 2 + (_b2i(b.isMember) - _b2i(a.isMember));
    });

    final isStudent = profile?.role == 'student';
    return Scaffold(
      extendBody: isStudent,
      bottomNavigationBar:
          isStudent ? const AppBottomNav(current: AppTab.clubs) : null,
      appBar: AppBar(
        title: Text(isAr ? 'النوادي' : 'Clubs'),
        actions: [
          if (profile?.role == 'club_admin') ...[
            IconButton(
              icon: const Icon(Icons.more_horiz),
              tooltip: isAr ? 'المزيد' : 'Plus',
              onPressed: () => context.push('/club-plus'),
            ),
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: isAr ? 'تسجيل الخروج' : 'Se déconnecter',
              onPressed: () => _confirmLogout(isAr),
            ),
          ],
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(clubsProvider.notifier).loadClubs();
          await ref.read(publicationsProvider.notifier).loadPublications();
        },
        child: Builder(
          builder: (context) {
            if (_tab == 0 && state.loading && state.clubs.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_tab == 0 && state.error != null && state.clubs.isEmpty) {
              return LoadErrorView(
                onRetry: () => ref.read(clubsProvider.notifier).loadClubs(),
              );
            }
            return ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, isStudent ? 150 : 24),
              children: [
                // Onglets Clubs | Actualités (preview design)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      _tabButton(0, isAr ? 'النوادي' : 'Clubs', isDark),
                      _tabButton(1, isAr ? 'الأخبار' : 'Actualités', isDark),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_tab == 1) ...[
                  if (profile?.role == 'club_admin' &&
                      profile?.clubId != null) ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () =>
                            context.push('/clubs/${profile!.clubId}/publish'),
                        icon: const Icon(Icons.send_outlined),
                        label: Text(isAr ? 'انشر' : 'Publier'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.lime,
                          foregroundColor: AppColors.ink,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          textStyle: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (publicationsState.loading &&
                      publicationsState.publications.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (publicationsState.error != null &&
                      publicationsState.publications.isEmpty)
                    LoadErrorView(
                      onRetry: () => ref
                          .read(publicationsProvider.notifier)
                          .loadPublications(),
                    )
                  else if (publicationsState.publications.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          isAr
                              ? 'ما فماش أخبار بعد من النوادي'
                              : 'Aucune actualité des clubs pour le moment',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    )
                  else
                    for (final pub in publicationsState.publications)
                      ClubPublicationCard(
                        publication: pub,
                        isAr: isAr,
                        onTap: () =>
                            context.push('/clubs/publications/${pub.id}'),
                        onViewClub: () => context.push('/clubs/${pub.clubId}'),
                        onEdit: (profile?.role == 'admin' ||
                                (profile?.role == 'club_admin' &&
                                    profile?.clubId == pub.clubId))
                            ? () => context
                                .push('/clubs/${pub.clubId}/publish/${pub.id}')
                            : null,
                        onDelete: (profile?.role == 'admin' ||
                                (profile?.role == 'club_admin' &&
                                    profile?.clubId == pub.clubId))
                            ? () => _confirmDeletePublication(pub, isAr)
                            : null,
                      ),
                ] else ...[
                  TextField(
                    onChanged: (v) => setState(() => _query = v.trim()),
                    decoration: InputDecoration(
                      hintText:
                          isAr ? 'لوّج على نادي...' : 'Chercher un club...',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: cardColor,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: borderColor),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _chip('', isAr ? 'الكل' : 'Tous', isDark, textColor,
                            borderColor),
                        for (final cat in clubCategories)
                          _chip(cat, clubCategoryLabel(cat, isAr), isDark,
                              textColor, borderColor),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (clubs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          isAr ? 'ما فماش نوادي' : 'Aucun club pour le moment',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    )
                  else
                    for (final club in clubs)
                      _clubCard(club, isAr, isDark, cardColor, borderColor,
                          textColor, profile),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tabButton(int index, String label, bool isDark) {
    final selected = _tab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.teal : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? Colors.white
                  : (isDark ? AppColors.cream : AppColors.ink),
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(String value, String label, bool isDark, Color textColor,
      Color borderColor) {
    final selected = _category == value;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _category = value),
        selectedColor: AppColors.teal,
        labelStyle: TextStyle(
          color: selected ? Colors.white : textColor,
          fontWeight: FontWeight.bold,
        ),
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        side: BorderSide(color: selected ? AppColors.teal : borderColor),
        showCheckmark: false,
      ),
    );
  }

  Widget _clubCard(Club club, bool isAr, bool isDark, Color cardColor,
      Color borderColor, Color textColor, StudentProfile? profile) {
    final isOwn = profile?.clubId == club.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor),
      ),
      child: InkWell(
        onTap: () => context.push('/clubs/${club.id}'),
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  clubAvatar(club),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          club.name(isAr),
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          children: [
                            _badge(
                                clubCategoryLabel(club.category, isAr),
                                isDark
                                    ? const Color(0xFF17394A)
                                    : const Color(0xFFEFEFF1),
                                isDark ? AppColors.tealLight : AppColors.teal),
                            if (club.isMember)
                              _badge(
                                  isAr ? 'عضو ✓' : 'Membre ✓',
                                  isDark
                                      ? const Color(0xFF26262A)
                                      : const Color(0xFFDFF5EE),
                                  isDark
                                      ? AppColors.lime
                                      : const Color(0xFF06735A)),
                            if (!club.isActive)
                              _badge(
                                  isAr ? 'غير نشط' : 'Inactif',
                                  isDark
                                      ? const Color(0xFF26262A)
                                      : const Color(0xFFEFEFF1),
                                  AppColors.pink),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (club.displayShort.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  club.displayShort,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 14),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.people_outline,
                      size: 18, color: AppColors.muted),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      isAr
                          ? '${club.memberCount} عضو في Mon Campus'
                          : '${club.memberCount} membres sur Mon Campus',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isOwn)
                    FilledButton.icon(
                      onPressed: () => context.push('/clubs/${club.id}/edit'),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(isAr ? 'عدّل ناديّ' : 'Modifier mon club',
                          maxLines: 1),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: () => _onJoinPressed(club, isAr),
                      icon: Icon(
                        club.joinUrl.isNotEmpty
                            ? Icons.open_in_new
                            : Icons.person_add_outlined,
                        size: 18,
                      ),
                      label: Text(
                          club.isMember && club.joinUrl.isNotEmpty
                              ? (isAr ? 'شوف الموقع' : 'Voir le site')
                              : (isAr ? 'انضم' : 'Rejoindre'),
                          maxLines: 1),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label,
          style:
              TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.bold)),
    );
  }
}

int _b2i(bool b) => b ? 1 : 0;
