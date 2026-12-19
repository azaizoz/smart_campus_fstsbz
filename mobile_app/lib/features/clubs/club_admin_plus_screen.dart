import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import 'club_widgets.dart';
import 'clubs_provider.dart';

/// « Plus » خاص بمسؤول النادي — صفحة منفصلة كلياً عن Plus متاع الطلبة
/// (maquette validée 2026-12-18) : carte club, menu (Mon club /
/// Assistant IA / Paramètres), membres avec rôles, déconnexion.
/// Aucun élément étudiant : ni Emploi, ni Notes, ni Ftouri, ni barre
/// de navigation étudiante.
class ClubAdminPlusScreen extends ConsumerStatefulWidget {
  const ClubAdminPlusScreen({super.key});

  @override
  ConsumerState<ClubAdminPlusScreen> createState() =>
      _ClubAdminPlusScreenState();
}

class _ClubAdminPlusScreenState extends ConsumerState<ClubAdminPlusScreen> {
  List<Map<String, dynamic>> _members = [];
  bool _loading = false;
  bool _error = false;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(clubsProvider).clubs.isEmpty) {
        ref.read(clubsProvider.notifier).loadClubs();
      }
      _loadMembers();
    });
  }

  Future<void> _loadMembers() async {
    final profile = ref.read(authProvider).profile;
    if (profile?.clubId == null) return;
    _requested = true;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = false;
      });
    }
    try {
      final members =
          await ref.read(clubsProvider.notifier).fetchMembers(profile!.clubId!);
      if (!mounted) return;
      setState(() {
        _members = members;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  String _memberName(Map<String, dynamic> member, bool isAr) {
    final preferred =
        (isAr ? member['fullNameAr'] : member['fullNameFr']) as String? ?? '';
    if (preferred.trim().isNotEmpty) return preferred;
    final fallback = member['fullNameFr'] as String? ?? '';
    return fallback.trim().isNotEmpty ? fallback : (isAr ? 'عضو' : 'Membre');
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'MC';
    if (parts.length == 1) {
      final word = parts.first;
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  Future<void> _pickMemberRole(
      Map<String, dynamic> member, bool isAr, bool isDark) async {
    final profile = ref.read(authProvider).profile;
    final clubId = profile?.clubId;
    final userId = member['userId'] as String?;
    if (clubId == null || userId == null) return;
    var selected = member['memberRole'] as String? ?? 'membre';
    if (!clubMemberRoles.contains(selected)) selected = 'membre';
    var saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final textColor = isDark ? AppColors.cream : AppColors.ink;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AppColors.muted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isAr
                          ? 'دور ${_memberName(member, isAr)}'
                          : 'Rôle de ${_memberName(member, isAr)}',
                      style: TextStyle(
                        color: textColor,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    RadioGroup<String>(
                      groupValue: selected,
                      onChanged: (value) {
                        if (!saving && value != null) {
                          setSheetState(() => selected = value);
                        }
                      },
                      child: Column(
                        children: [
                          for (final role in clubMemberRoles)
                            RadioListTile<String>(
                              value: role,
                              enabled: !saving,
                              activeColor: AppColors.teal,
                              contentPadding: EdgeInsets.zero,
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      clubMemberRoleLabel(role, isAr),
                                      style: TextStyle(color: textColor),
                                    ),
                                  ),
                                  clubMemberRoleBadge(role, isAr, isDark),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: saving
                          ? null
                          : () async {
                              setSheetState(() => saving = true);
                              final err = await ref
                                  .read(clubsProvider.notifier)
                                  .updateMemberRole(clubId, userId, selected);
                              if (!sheetContext.mounted) return;
                              if (err != null) {
                                setSheetState(() => saving = false);
                                ScaffoldMessenger.of(sheetContext).showSnackBar(
                                  SnackBar(
                                    content: Text(isAr
                                        ? 'صارت مشكلة، عاود حاول'
                                        : 'Une erreur est survenue, réessaie'),
                                  ),
                                );
                                return;
                              }
                              if (mounted) {
                                setState(() {
                                  _members = _members
                                      .map((m) => m['userId'] == userId
                                          ? {...m, 'memberRole': selected}
                                          : m)
                                      .toList();
                                });
                              }
                              Navigator.of(sheetContext).pop();
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text(isAr
                                        ? 'تحدّث الدور'
                                        : 'Rôle mis à jour'),
                                  ),
                                );
                              }
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      child: saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              isAr ? 'حفظ' : 'Enregistrer',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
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

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final profile = ref.watch(authProvider).profile;
    final clubsState = ref.watch(clubsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    final club = profile?.clubId == null
        ? null
        : clubsState.clubs.where((c) => c.id == profile!.clubId).firstOrNull;
    final clubName = club?.name(isAr) ??
        (profile == null
            ? 'Mon Campus'
            : (isAr ? profile.fullNameAr : profile.fullNameFr));
    if (!_requested && profile?.clubId != null) {
      _requested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMembers());
    }

    BoxDecoration cardDecoration() => BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor),
          boxShadow: isDark
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
        );

    Widget menuRow({
      required IconData icon,
      required Color tileColor,
      required String label,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tileColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppColors.ink, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.muted, size: 22),
            ],
          ),
        ),
      );
    }

    const tileYellow = Color(0xFFFFEFC2);
    const tileLime = Color(0xFFE7F6C9);
    const tilePink = Color(0xFFF9DCEB);
    const tileBlue = Color(0xFFD9EAF5);
    // ألوان avatars الأعضاء كيف الـ maquette
    const avatarColors = <(Color, Color)>[
      (AppColors.teal, AppColors.lime),
      (AppColors.pink, AppColors.ink),
      (AppColors.yellow, AppColors.ink),
      (AppColors.lime, AppColors.ink),
      (Color(0xFFE8DFC8), AppColors.ink),
      (Color(0xFFD9EAF5), AppColors.ink),
    ];

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  isAr ? 'المزيد' : 'Plus',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(
                    color: AppColors.lime,
                    shape: BoxShape.circle,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.home_outlined),
                  tooltip: isAr ? 'الرئيسية' : 'Accueil',
                  onPressed: () => context.go('/clubs'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Carte club
            Container(
              decoration: cardDecoration(),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  if (club != null)
                    clubProfileAvatar(club, size: 60)
                  else
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: AppColors.teal,
                      foregroundColor: AppColors.lime,
                      child: Text(
                        clubName.trim().isEmpty
                            ? 'C'
                            : clubName.trim()[0].toUpperCase(),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          clubName,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isAr ? 'مسؤول نادي' : 'Responsable de club',
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 13,
                          ),
                        ),
                        if (profile != null)
                          Text(
                            profile.email,
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12.5,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Menu
            Container(
              decoration: cardDecoration(),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Column(
                children: [
                  menuRow(
                    icon: Icons.groups_outlined,
                    tileColor: tileYellow,
                    label: isAr ? 'ناديّ' : 'Mon club',
                    subtitle: isAr
                        ? 'صفحة النادي ومعلوماته'
                        : 'Page et informations du club',
                    onTap: () {
                      if (profile?.clubId != null) {
                        context.push('/clubs/${profile!.clubId}');
                      } else {
                        context.push('/clubs');
                      }
                    },
                  ),
                  menuRow(
                    icon: Icons.send_outlined,
                    tileColor: tileBlue,
                    label: isAr ? 'انشر' : 'Publier',
                    subtitle: isAr
                        ? 'شارك خبر مع الطلبة والأساتذة'
                        : 'Partager une actualité du club',
                    onTap: () {
                      if (profile?.clubId != null) {
                        context.push('/clubs/${profile!.clubId}/publish');
                      } else {
                        context.push('/clubs?tab=actualites');
                      }
                    },
                  ),
                  menuRow(
                    icon: Icons.smart_toy_outlined,
                    tileColor: tileLime,
                    label: isAr ? 'المساعد الذكي' : 'Assistant IA',
                    subtitle: isAr ? 'اطرح سؤالاً' : 'Poser une question',
                    onTap: () => context.push('/chatbot'),
                  ),
                  menuRow(
                    icon: Icons.tune,
                    tileColor: tilePink,
                    label: isAr ? 'الإعدادات' : 'Paramètres',
                    subtitle: isAr
                        ? 'اللغة والمظهر والإشعارات'
                        : 'Langue, thème et notifications',
                    onTap: () => context.push('/settings'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            // Membres
            Row(
              children: [
                Text(
                  isAr ? 'أعضاء ناديّ' : 'Membres de mon club',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    isAr ? 'جديد' : 'NOUVEAU',
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              isAr
                  ? '${_members.length} عضو. المس عضواً لتغيير دوره'
                  : '${_members.length} membres. Touchez un membre pour changer son rôle',
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: cardDecoration(),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _error
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Text(
                                isAr
                                    ? 'ما نجمناش نجيبو الأعضاء'
                                    : 'Impossible de charger les membres',
                                style: TextStyle(color: textColor),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton(
                                onPressed: _loadMembers,
                                child: Text(isAr ? 'عاود حاول' : 'Réessayer'),
                              ),
                            ],
                          ),
                        )
                      : _members.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                isAr
                                    ? 'ما فماش أعضاء بعد في النادي'
                                    : 'Aucun membre dans le club pour le moment',
                                style: const TextStyle(color: AppColors.muted),
                                textAlign: TextAlign.center,
                              ),
                            )
                          : Column(
                              children: [
                                for (var i = 0; i < _members.length; i++)
                                  InkWell(
                                    onTap: () => _pickMemberRole(
                                        _members[i], isAr, isDark),
                                    borderRadius: BorderRadius.circular(16),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 10),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 24,
                                            backgroundColor: avatarColors[
                                                    i % avatarColors.length]
                                                .$1,
                                            foregroundColor: avatarColors[
                                                    i % avatarColors.length]
                                                .$2,
                                            child: Text(
                                              _initials(_memberName(
                                                  _members[i], isAr)),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _memberName(
                                                      _members[i], isAr),
                                                  style: TextStyle(
                                                    color: textColor,
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  (_members[i]['groupCode']
                                                              as String?)
                                                          ?.replaceAll(
                                                              '-', ' · ') ??
                                                      (_members[i]['role'] ==
                                                              'professor'
                                                          ? (isAr
                                                              ? 'أستاذ'
                                                              : 'Professeur')
                                                          : (isAr
                                                              ? 'طالب'
                                                              : 'Étudiant')),
                                                  style: const TextStyle(
                                                    color: AppColors.muted,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          clubMemberRoleBadge(
                                            _members[i]['memberRole']
                                                    as String? ??
                                                'membre',
                                            isAr,
                                            isDark,
                                          ),
                                          const SizedBox(width: 4),
                                          const Icon(Icons.chevron_right,
                                              color: AppColors.muted, size: 20),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
            ),
            const SizedBox(height: 16),
            // Déconnexion
            InkWell(
              onTap: () => _confirmLogout(isAr),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 58,
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF4A2438)
                        : const Color(0xFFF3C6DC),
                    width: 1.5,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.logout,
                      color: AppColors.pink,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      isAr ? 'تسجيل الخروج' : 'Se déconnecter',
                      style: const TextStyle(
                        color: AppColors.pink,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
