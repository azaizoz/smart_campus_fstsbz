import 'package:shared_preferences/shared_preferences.dart';

/// Per-account local storage scoping.
///
/// Personal data on a shared phone must never leak between accounts:
/// every personal SharedPreferences key is suffixed with the uid.
/// [activeUidKey] records who is signed in so background isolates
/// (home-widget callback) and services without a Ref can scope too.
class UserScope {
  static const activeUidKey = 'active_uid';

  static String key(String base, String? uid) =>
      uid == null || uid.isEmpty ? '${base}_anon' : '${base}_$uid';

  static Future<String?> activeUid(SharedPreferences prefs) async =>
      prefs.getString(activeUidKey);

  /// One-time migration: legacy unkeyed data is claimed by the first
  /// signed-in account that asks for it, then the legacy key is gone
  /// so no later account can see it.
  static Future<String?> readMigrating(
      SharedPreferences prefs, String base, String? uid) async {
    final scoped = key(base, uid);
    final value = prefs.getString(scoped);
    if (value != null) return value;
    if (uid == null || uid.isEmpty) return null;
    final legacy = prefs.getString(base);
    if (legacy != null) {
      await prefs.setString(scoped, legacy);
      await prefs.remove(base);
      return legacy;
    }
    return null;
  }
}
