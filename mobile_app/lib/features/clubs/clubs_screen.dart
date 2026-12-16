import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_provider.dart';
import 'clubs_provider.dart';
import '../../core/widgets/load_error_view.dart';

class ClubsScreen extends ConsumerWidget {
  const ClubsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(clubsProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final role = ref.watch(authProvider).profile?.role;

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'النوادي' : 'Clubs'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(clubsProvider.notifier).loadClubs(),
        child: Builder(
          builder: (context) {
            if (state.loading && state.clubs.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.error != null && state.clubs.isEmpty) {
              return LoadErrorView(
                onRetry: () => ref.read(clubsProvider.notifier).loadClubs(),
              );
            }
            if (state.clubs.isEmpty) {
              return Center(
                child: Text(
                  isAr ? 'لا توجد نوادي بعد' : 'Aucun club pour le moment',
                  textAlign: TextAlign.center,
                ),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: state.clubs.length,
              itemBuilder: (context, index) {
                final club = state.clubs[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                isAr ? club.nameAr : club.nameFr,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.group_outlined, size: 16),
                                const SizedBox(width: 4),
                                Text('${club.memberCount}'),
                              ],
                            ),
                          ],
                        ),
                        if (club.category.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.indigo.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              club.category,
                              style: const TextStyle(fontSize: 11, color: Colors.indigo, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                        if ((isAr ? club.descriptionAr : club.descriptionFr).isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(isAr ? club.descriptionAr : club.descriptionFr),
                        ],
                        if (role == 'student') ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: club.isMember
                                ? OutlinedButton.icon(
                                    onPressed: () async {
                                      final err = await ref.read(clubsProvider.notifier).leaveClub(club.id);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(err ??
                                              (isAr ? 'غادرت النادي' : 'Vous avez quitté le club')),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.logout),
                                    label: Text(isAr ? 'مغادرة' : 'Quitter'),
                                  )
                                : FilledButton.icon(
                                    onPressed: () async {
                                      final err = await ref.read(clubsProvider.notifier).joinClub(club.id);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(err ??
                                              (isAr ? 'انضممت إلى النادي' : 'Vous avez rejoint le club')),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.group_add_outlined),
                                    label: Text(isAr ? 'انضمام' : 'Rejoindre'),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
