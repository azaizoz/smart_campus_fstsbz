import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_provider.dart';
import 'announcements_provider.dart';
import '../../core/widgets/load_error_view.dart';

class AnnouncementsScreen extends ConsumerWidget {
  const AnnouncementsScreen({super.key, this.highlightId});

  /// Announcement to surface first + outline (from a notification tap).
  final String? highlightId;

  String _scopeLabel(String scope, bool isAr) {
    switch (scope) {
      case 'department':
        return isAr ? 'قسم' : 'Département';
      case 'group':
        return isAr ? 'مجموعة' : 'Groupe';
      default:
        return isAr ? 'الكل' : 'Tous';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(announcementsProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الإعلانات' : 'Annonces'),
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(announcementsProvider.notifier).loadAnnouncements(),
        child: Builder(
          builder: (context) {
            if (state.loading && state.announcements.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.error != null && state.announcements.isEmpty) {
              return LoadErrorView(
                onRetry: () => ref
                    .read(announcementsProvider.notifier)
                    .loadAnnouncements(),
              );
            }
            if (state.announcements.isEmpty) {
              return Center(
                child: Text(
                  isAr ? 'لا توجد إعلانات' : 'Aucune annonce',
                  textAlign: TextAlign.center,
                ),
              );
            }
            final items = [...state.announcements];
            if (highlightId != null) {
              items.sort((x, y) => x.id == highlightId
                  ? -1
                  : y.id == highlightId
                      ? 1
                      : 0);
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final a = items[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: a.id == highlightId
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(
                              color: Color(0xFF1974A0), width: 2),
                        )
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.indigo.shade50,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _scopeLabel(a.targetScope, isAr),
                                style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.indigo.shade700),
                              ),
                            ),
                            if (a.createdAt != null)
                              Text(
                                a.createdAt!.length >= 10
                                    ? a.createdAt!.substring(0, 10)
                                    : a.createdAt!,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isAr ? a.titleAr : a.titleFr,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(isAr ? a.bodyAr : a.bodyFr),
                        const SizedBox(height: 8),
                        Text(
                          a.createdByName,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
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
