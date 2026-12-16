import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../l10n/app_localizations.dart';
import '../auth/auth_provider.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final profile = ref.watch(authProvider).profile;
    final locale = ref.watch(localeProvider);
    final isAr = locale.languageCode == 'ar';

    if (profile == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.profileTab),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/timetable'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? profile.fullNameAr : profile.fullNameFr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(profile.email),
                  const Divider(height: 24),
                  _InfoRow(
                    label: l10n.studentCodeLabel,
                    value: profile.studentCode ?? '—',
                  ),
                  _InfoRow(
                    label: l10n.departmentLabel,
                    value: isAr
                        ? (profile.departmentNameAr ?? profile.departmentId)
                        : (profile.departmentNameFr ?? profile.departmentId),
                  ),
                  _InfoRow(
                    label: l10n.groupLabel,
                    value: profile.groupCode ?? profile.groupId ?? '—',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.language),
              title: Text(l10n.languageLabel),
              trailing: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'fr', label: Text('FR')),
                  ButtonSegment(value: 'ar', label: Text('AR')),
                ],
                selected: {locale.languageCode},
                onSelectionChanged: (values) {
                  ref.read(authProvider.notifier).setLanguage(values.first);
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () async {
              // Logout wipes the offline cache on this phone: confirm first.
              final confirm = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(isAr ? 'تسجيل الخروج' : 'Se déconnecter'),
                  content: Text(isAr
                      ? 'سيتم حذف البيانات المخزنة على هذا الهاتف (الجدول، النتائج، الإعلانات).'
                      : 'Les données enregistrées sur ce téléphone (emploi, notes, annonces) seront supprimées.'),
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
            },
            icon: const Icon(Icons.logout),
            label: Text(l10n.signOut),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(value),
        ],
      ),
    );
  }
}
