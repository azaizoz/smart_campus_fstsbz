import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_provider.dart';
import 'notification_router.dart';
import 'notifications_provider.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  IconData _iconFor(String type) {
    switch (type) {
      case 'cancellation':
        return Icons.event_busy_outlined;
      case 'slot_added':
        return Icons.event_available_outlined;
      case 'grade_published':
        return Icons.school_outlined;
      case 'exam_created':
        return Icons.quiz_outlined;
      case 'announcement':
        return Icons.campaign_outlined;
      case 'club_publication':
        return Icons.groups_outlined;
      case 'cours_published':
        return Icons.picture_as_pdf_outlined;
      case 'class_restored':
        return Icons.event_available_outlined;
      case 'support_reply':
        return Icons.support_agent_outlined;
      case 'ftouri_gift':
        return Icons.restaurant_outlined;
      default:
        return Icons.notifications_outlined;
    }
  }

  String _timeLabel(String iso) {
    if (iso.length < 16) return iso;
    return iso.substring(0, 16).replaceAll('T', ' ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final state = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الإشعارات' : 'Notifications'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(notificationsProvider.notifier).refresh(),
        child: state.loading && state.items.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : state.items.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 120),
                      Center(
                        child: Text(isAr
                            ? 'لا توجد إشعارات بعد'
                            : 'No notifications yet'),
                      ),
                    ],
                  )
                : ListView.builder(
                    itemCount: state.items.length,
                    itemBuilder: (context, index) {
                      final n = state.items[index];
                      return ListTile(
                        leading: Icon(
                          _iconFor(n.type),
                          color: n.isRead ? Colors.grey : Colors.indigo,
                        ),
                        title: Text(
                          n.title,
                          style: TextStyle(
                            fontWeight:
                                n.isRead ? FontWeight.normal : FontWeight.bold,
                          ),
                        ),
                        subtitle: Text('${n.body}\n${_timeLabel(n.createdAt)}'),
                        isThreeLine: true,
                        tileColor: n.isRead
                            ? null
                            : Colors.indigo.withValues(alpha: 0.05),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          ref
                              .read(notificationsProvider.notifier)
                              .markRead(n.id);
                          // Every notification opens its place.
                          context.push(notificationRoute(n.type, n.data));
                        },
                      );
                    },
                  ),
      ),
    );
  }
}
