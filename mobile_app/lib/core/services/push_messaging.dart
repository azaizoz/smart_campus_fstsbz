import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/notifications/notification_router.dart';
import '../../features/notifications/notifications_provider.dart';
import '../platform.dart';
import 'api_client.dart';

bool _pushMessagingStarted = false;

/// Registers this device for push notifications (best-effort, never throws)
/// and starts the foreground-message listener (refreshes the inbox).
/// Call after the user is authenticated (sign-in or session restore).
Future<void> registerPushToken(Ref ref, ApiClient api) async {
  // FCM has no Linux implementation: the notifications inbox is
  // refreshed on open / resume / light polling instead (app.dart).
  if (isLinuxDesktop) return;
  try {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    final token = await messaging.getToken();
    if (token != null) {
      await api.postJson('/notifications/token', {
        'token': token,
        'platform': 'android',
      });
    }
    if (!_pushMessagingStarted) {
      _pushMessagingStarted = true;
      messaging.onTokenRefresh.listen((newToken) async {
        try {
          await api.postJson('/notifications/token', {
            'token': newToken,
            'platform': 'android',
          });
        } catch (_) {}
      });
      FirebaseMessaging.onMessage.listen((_) {
        ref.read(notificationsProvider.notifier).refresh();
      });
      // Push tap while app is in background: open the notification's place.
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        ref.read(notificationsProvider.notifier).refresh();
        openNotificationRoute(notificationRoute(
          message.data['type']?.toString() ?? 'general',
          message.data,
        ));
      });
      // Push tap that launched the app from killed state.
      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        openNotificationRoute(notificationRoute(
          initial.data['type']?.toString() ?? 'general',
          initial.data,
        ));
      }
      flushPendingNotificationRoute();
    }
  } catch (_) {
    // Push is best-effort: the inbox still works without a token.
  }
}
