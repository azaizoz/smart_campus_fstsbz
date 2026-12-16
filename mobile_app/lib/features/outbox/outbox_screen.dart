import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/outbox.dart';
import '../auth/auth_provider.dart';

/// "Actions en attente" — the outbox queue: actions the user did while
/// offline, waiting for connectivity. Sent items disappear on their own;
/// failed ones can be retried, expired QR scans are shown as expired.
class OutboxScreen extends ConsumerWidget {
  const OutboxScreen({super.key});

  String _typeLabel(String type, bool isAr) {
    switch (type) {
      case 'reminder_create':
        return isAr ? 'تذكير' : 'Rappel';
      case 'ticket_create':
        return isAr ? 'تذكرة دعم' : 'Ticket support';
      case 'club_join':
        return isAr ? 'انضمام إلى نادٍ' : 'Rejoindre un club';
      case 'club_leave':
        return isAr ? 'مغادرة نادٍ' : 'Quitter un club';
      case 'qr_scan':
        return isAr ? 'مسح QR' : 'Scan QR';
      default:
        return type;
    }
  }

  String _statusLabel(String status, bool isAr) {
    switch (status) {
      case 'failed':
        return isAr ? 'فشل — نعاود' : 'Échec — réessayer';
      case 'expired':
        return isAr ? 'انتهت الصلاحية' : 'Expiré';
      default:
        return isAr ? 'في الانتظار' : 'En attente';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(outboxProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الإجراءات المعلقة' : 'Actions en attente'),
      ),
      body: items.isEmpty
          ? Center(
              child: Text(
                isAr
                    ? 'ما فماش إجراءات تستنى الـ connexion'
                    : 'Aucune action en attente de connexion',
                textAlign: TextAlign.center,
              ),
            )
          : RefreshIndicator(
              onRefresh: () => ref.read(outboxProvider.notifier).flush(),
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  return ListTile(
                    leading: const Icon(Icons.schedule),
                    title: Text(_typeLabel(item.type, isAr)),
                    subtitle: Text(_statusLabel(item.status, isAr)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.status == 'failed')
                          IconButton(
                            icon: const Icon(Icons.refresh),
                            tooltip: isAr ? 'إعادة المحاولة' : 'Réessayer',
                            onPressed: () => ref
                                .read(outboxProvider.notifier)
                                .retryItem(item.id),
                          ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: isAr ? 'حذف' : 'Supprimer',
                          onPressed: () => ref
                              .read(outboxProvider.notifier)
                              .removeItem(item.id),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
