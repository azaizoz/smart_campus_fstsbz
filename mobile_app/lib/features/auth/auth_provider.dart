import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/home_widgets.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_cache.dart';
import '../../core/services/push_messaging.dart';
import '../../core/services/user_scope.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final localeProvider = StateProvider<Locale>((ref) => const Locale('fr'));

class AuthState {
  final StudentProfile? profile;
  final bool loading;
  final String? errorKey;

  const AuthState({
    this.profile,
    this.loading = false,
    this.errorKey,
  });

  bool get isAuthenticated => profile != null;

  AuthState copyWith({
    StudentProfile? profile,
    bool clearProfile = false,
    bool? loading,
    String? errorKey,
    bool clearError = false,
  }) {
    return AuthState(
      profile: clearProfile ? null : (profile ?? this.profile),
      loading: loading ?? this.loading,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final Ref _ref;

  AuthNotifier(this._ref) : super(const AuthState(loading: true)) {
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      state = const AuthState(loading: false);
      return;
    }
    await _loadStudentProfile();
  }

  Future<void> signIn(String email, String password) async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      await _loadStudentProfile();
    } catch (_) {
      state = state.copyWith(
        loading: false,
        clearProfile: true,
        errorKey: 'invalidCredentials',
      );
    }
  }

  Future<void> _loadStudentProfile() async {
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/me');
      final profile = StudentProfile.fromMeResponse(data);

      // Professors use the app for QR attendance; club_admin accounts
      // manage their club page in-app. Only app admins stay on the web.
      if (profile.role != 'student' &&
          profile.role != 'professor' &&
          profile.role != 'club_admin') {
        await _clearCachedProfile();
        await FirebaseAuth.instance.signOut();
        state = const AuthState(
          loading: false,
          errorKey: 'studentOnlyError',
        );
        return;
      }

      await _saveCachedProfile(data);
      _ref.read(localeProvider.notifier).state = Locale(profile.preferredLocale);
      state = AuthState(profile: profile, loading: false);
      // Register this device for push notifications (best-effort, non-blocking).
      unawaited(registerPushToken(_ref, _ref.read(apiClientProvider)));
    } catch (err) {
      // A 401/403 means the session itself is invalid: sign out for real.
      // Any other failure (usually no connectivity) must NOT sign the
      // user out: fall back to the cached profile so the app keeps
      // working offline with the last known data.
      if (err is ApiException &&
          (err.statusCode == 401 || err.statusCode == 403)) {
        await _clearCachedProfile();
        await FirebaseAuth.instance.signOut();
        state = const AuthState(
          loading: false,
          errorKey: 'invalidCredentials',
        );
        return;
      }
      final cached = await _loadCachedProfile();
      if (cached != null) {
        _ref.read(localeProvider.notifier).state =
            Locale(cached.preferredLocale);
        state = AuthState(profile: cached, loading: false);
        return;
      }
      if (state.profile != null) {
        state = state.copyWith(loading: false);
        return;
      }
      await FirebaseAuth.instance.signOut();
      state = const AuthState(
        loading: false,
        errorKey: 'invalidCredentials',
      );
    }
  }

  /// Re-fetches the profile from the backend (called when connectivity
  /// returns). On failure it keeps the current profile (see above).
  Future<void> refreshProfile() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    await _loadStudentProfile();
  }

  Future<void> _saveCachedProfile(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await prefs.setString(UserScope.activeUidKey, uid);
    await prefs.setString('cached_profile_$uid', jsonEncode(data));
    await prefs.remove('cached_profile');
  }

  Future<StudentProfile?> _loadCachedProfile() async {
    final prefs = await SharedPreferences.getInstance();
    // Only ever the signed-in account's own cached profile.
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    var raw = prefs.getString('cached_profile_$uid');
    if (raw == null) {
      // Legacy unkeyed cache: accept only if it is this account.
      final legacy = prefs.getString('cached_profile');
      if (legacy != null) {
        try {
          final parsed = StudentProfile.fromMeResponse(
              jsonDecode(legacy) as Map<String, dynamic>);
          if (parsed.uid == uid) raw = legacy;
        } catch (_) {}
        await prefs.remove('cached_profile');
      }
    }
    if (raw == null || raw.isEmpty) return null;
    try {
      return StudentProfile.fromMeResponse(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearCachedProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) await prefs.remove('cached_profile_$uid');
    await prefs.remove('cached_profile');
    await prefs.remove(UserScope.activeUidKey);
  }

  Future<void> setLanguage(String localeCode) async {
    _ref.read(localeProvider.notifier).state = Locale(localeCode);
    try {
      await _ref.read(apiClientProvider).patchJson('/me/preferences', {
        'preferredLocale': localeCode,
      });
    } catch (_) {
      // Non-blocking preference sync
    }
  }

  /// Sends a Firebase password-reset email. Returns null on success,
  /// or the FirebaseAuthException code (e.g. 'invalid-email',
  /// 'user-not-found') on failure.
  Future<String?> sendPasswordReset(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      return e.code;
    } catch (_) {
      return 'unknown';
    }
  }

  Future<void> signOut() async {
    final uid = state.profile?.uid;
    // Unregister this device's push token from the account so the
    // next account on this phone never receives its pushes.
    try {
      await _ref.read(apiClientProvider).deleteJson('/notifications/token');
    } catch (_) {}
    // Home-screen widgets must not keep personal data after logout.
    await HomeWidgets.clear();
    await _clearCachedProfile();
    await FirebaseAuth.instance.signOut();
    state = const AuthState(loading: false);
    if (uid != null) {
      // Logout wipes the offline cache (and the pending outbox) so the
      // next user on this phone never sees the previous student's data.
      await OfflineCache().clearAll(uid);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('outbox_$uid');
    }
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>(
  (ref) => AuthNotifier(ref),
);
