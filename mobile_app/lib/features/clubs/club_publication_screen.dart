import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/load_error_view.dart';
import '../auth/auth_provider.dart';
import 'club_widgets.dart';
import 'clubs_provider.dart';

/// One club publication, opened from the Actualités feed or from a
/// notification. The owning club_admin (or app admin) can edit/delete.
class ClubPublicationScreen extends ConsumerWidget {
  final String publicationId;

  const ClubPublicationScreen({super.key, required this.publicationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final state = ref.watch(publicationsProvider);
    final profile = ref.watch(authProvider).profile;
    final pub = ref.watch(publicationsProvider.notifier).byId(publicationId);

    void snack(String msg) => ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));

    Future<void> confirmDelete() async {
      if (pub == null) return;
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
      if (!context.mounted) return;
      if (err == null) {
        snack(isAr ? 'تمسح المنشور' : 'Publication supprimée');
        context.pop();
      } else {
        snack(isAr
            ? 'صارت مشكلة، عاود حاول'
            : 'Une erreur est survenue, réessaie');
      }
    }

    final canManage = pub != null &&
        (profile?.role == 'admin' ||
            (profile?.role == 'club_admin' && profile?.clubId == pub.clubId));

    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'منشور النادي' : 'Publication')),
      body: pub == null
          ? state.loading
              ? const Center(child: CircularProgressIndicator())
              : LoadErrorView(
                  onRetry: () => ref
                      .read(publicationsProvider.notifier)
                      .loadPublications(),
                )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: [
                ClubPublicationCard(
                  publication: pub,
                  isAr: isAr,
                  onViewClub: () => context.push('/clubs/${pub.clubId}'),
                  onEdit: canManage
                      ? () =>
                          context.push('/clubs/${pub.clubId}/publish/${pub.id}')
                      : null,
                  onDelete: canManage ? confirmDelete : null,
                ),
              ],
            ),
    );
  }
}
