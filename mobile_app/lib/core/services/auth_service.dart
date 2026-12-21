import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../platform.dart';

/// Auth failure carrying a stable code (Firebase-style, e.g.
/// 'invalid-email', 'user-not-found', 'wrong-password'). Raw text is
/// never shown to the user; callers map codes to friendly messages.
class AuthException implements Exception {
  final String code;
  const AuthException(this.code);
  @override
  String toString() => 'AuthException($code)';
}

/// One auth surface for both platforms.
///
/// Android keeps FirebaseAuth exactly as before. Firebase has no
/// official Linux implementation, so on Linux this talks to the
/// Identity Toolkit REST API directly: signInWithPassword returns
/// the same ID token the backend already verifies, and the refresh
/// token is kept in the system secret store (libsecret via
/// `secret-tool`, i.e. KDE Wallet / GNOME Keyring) with a 0600 file
/// fallback under ~/.config/mon-campus when no secret service
/// answers. No unofficial Firebase package is involved.
abstract class AuthService {
  static final AuthService instance =
      isDesktop ? RestAuthService() : FirebaseAuthService();

  /// Loads any persisted session (Linux refresh token). No-op on
  /// Android, where FirebaseAuth restores its own session.
  Future<void> restore();

  String? get uid;
  bool get isSignedIn => uid != null;

  Future<void> signIn(String email, String password);
  Future<void> signOut();

  /// Current ID token for the backend, refreshing when needed.
  /// Throws [AuthException] when there is no usable session.
  Future<String> idToken({bool forceRefresh = false});

  /// Sends the password-reset email. Returns null on success or an
  /// error code ('invalid-email', 'user-not-found', ...).
  Future<String?> sendPasswordReset(String email);
}

class FirebaseAuthService extends AuthService {
  @override
  Future<void> restore() async {}

  @override
  String? get uid => FirebaseAuth.instance.currentUser?.uid;

  @override
  Future<void> signIn(String email, String password) async {
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthException(e.code);
    }
  }

  @override
  Future<void> signOut() => FirebaseAuth.instance.signOut();

  @override
  Future<String> idToken({bool forceRefresh = false}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const AuthException('no-session');
    final token = await user.getIdToken(forceRefresh);
    if (token == null || token.isEmpty) {
      throw const AuthException('no-session');
    }
    return token;
  }

  @override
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
}

/// Where the Linux refresh token lives: libsecret first
/// (KDE Wallet on Fedora), 0600 file fallback.
class _SecretStore {
  static const _service = 'mon-campus';
  static const _account = 'session';

  static File get _fallbackFile {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '.';
      return File('$appData\\MonCampus\\session.json');
    }
    final configHome = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'] ?? '.';
    final base = (configHome != null && configHome.isNotEmpty)
        ? configHome
        : '$home/.config';
    return File('$base/mon-campus/session.json');
  }

  static Future<String?> read() async {
    try {
      final result = await Process.run('secret-tool', [
        'lookup',
        'service',
        _service,
        'account',
        _account,
      ]).timeout(const Duration(seconds: 5));
      final value = (result.stdout as String).trim();
      if (result.exitCode == 0 && value.isNotEmpty) return value;
    } catch (_) {
      // No secret service (or locked wallet): fall through to file.
    }
    try {
      final file = _fallbackFile;
      if (await file.exists()) {
        final value = (await file.readAsString()).trim();
        if (value.isNotEmpty) return value;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> write(String value) async {
    try {
      final process = await Process.start('secret-tool', [
        'store',
        '--label=Mon Campus session',
        'service',
        _service,
        'account',
        _account,
      ]);
      process.stdin.write(value);
      await process.stdin.close();
      final exit = await process.exitCode.timeout(const Duration(seconds: 5));
      if (exit == 0) {
        // Secret service owns it now; drop any stale fallback file.
        try {
          if (await _fallbackFile.exists()) await _fallbackFile.delete();
        } catch (_) {}
        return;
      }
    } catch (_) {}
    // Fallback: ~/.config/mon-campus/session.json, 0700 dir / 0600 file.
    final file = _fallbackFile;
    await file.parent.create(recursive: true);
    if (!Platform.isWindows) await Process.run('chmod', ['700', file.parent.path]);
    await file.writeAsString(value, flush: true);
    if (!Platform.isWindows) await Process.run('chmod', ['600', file.path]);
  }

  static Future<void> clear() async {
    try {
      await Process.run('secret-tool', [
        'clear',
        'service',
        _service,
        'account',
        _account,
      ]).timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      if (await _fallbackFile.exists()) await _fallbackFile.delete();
    } catch (_) {}
  }
}

class RestAuthService extends AuthService {
  RestAuthService({
    http.Client? httpClient,
    Future<void> Function(String value)? persistSession,
    Future<String?> Function()? readSession,
    Future<void> Function()? clearSession,
  })  : _http = httpClient ?? http.Client(),
        _persistSession = persistSession ?? _SecretStore.write,
        _readSession = readSession ?? _SecretStore.read,
        _clearSession = clearSession ?? _SecretStore.clear;

  final http.Client _http;
  final Future<void> Function(String value) _persistSession;
  final Future<String?> Function() _readSession;
  final Future<void> Function() _clearSession;
  String? _uid;
  String? _refreshToken;
  String? _idToken;
  DateTime? _idTokenExpiry;
  Future<String>? _refreshInFlight;

  String get _identityBase => AppConfig.useEmulator
      ? 'http://${AppConfig.emulatorHost}:${AppConfig.authEmulatorPort}'
          '/identitytoolkit.googleapis.com/v1'
      : 'https://identitytoolkit.googleapis.com/v1';

  String get _tokenBase => AppConfig.useEmulator
      ? 'http://${AppConfig.emulatorHost}:${AppConfig.authEmulatorPort}'
          '/securetoken.googleapis.com/v1'
      : 'https://securetoken.googleapis.com/v1';

  @override
  String? get uid => _uid;

  @override
  Future<void> restore() async {
    try {
      final raw = await _readSession();
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _uid = map['uid'] as String?;
      _refreshToken = map['refreshToken'] as String?;
      if (_uid == null || _refreshToken == null) {
        _uid = null;
        _refreshToken = null;
      }
    } catch (_) {
      _uid = null;
      _refreshToken = null;
    }
  }

  Future<void> _persist() async {
    if (_uid == null || _refreshToken == null) return;
    await _persistSession(jsonEncode({
      'uid': _uid,
      'refreshToken': _refreshToken,
    }));
  }

  @override
  Future<void> signIn(String email, String password) async {
    final res = await _http
        .post(
          Uri.parse(
              '$_identityBase/accounts:signInWithPassword?key=${AppConfig.firebaseApiKey}'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'email': email.trim(),
            'password': password,
            'returnSecureToken': true,
          }),
        )
        .timeout(const Duration(seconds: 20));
    final map = _decode(res);
    _uid = map['localId'] as String?;
    _refreshToken = map['refreshToken'] as String?;
    _idToken = map['idToken'] as String?;
    _idTokenExpiry = DateTime.now().add(
      Duration(seconds: int.tryParse('${map['expiresIn']}') ?? 3600),
    );
    if (_uid == null || _refreshToken == null || _idToken == null) {
      await signOut();
      throw const AuthException('invalid-credential');
    }
    await _persist();
  }

  @override
  Future<void> signOut() async {
    _uid = null;
    _refreshToken = null;
    _idToken = null;
    _idTokenExpiry = null;
    await _clearSession();
  }

  @override
  Future<String> idToken({bool forceRefresh = false}) async {
    final cached = _idToken;
    final expiry = _idTokenExpiry;
    if (!forceRefresh &&
        cached != null &&
        expiry != null &&
        DateTime.now().isBefore(expiry.subtract(const Duration(seconds: 60)))) {
      return cached;
    }
    if (_refreshToken == null) throw const AuthException('no-session');
    // Share one in-flight refresh between concurrent API calls.
    return _refreshInFlight ??= _refresh().whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<String> _refresh() async {
    final res = await _http.post(
      Uri.parse('$_tokenBase/token?key=${AppConfig.firebaseApiKey}'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'refresh_token',
        'refresh_token': _refreshToken!,
      },
    ).timeout(const Duration(seconds: 20));
    Map<String, dynamic> map;
    try {
      map = _decode(res);
    } on AuthException {
      // Refresh token revoked/expired: the session is really over.
      await signOut();
      rethrow;
    }
    _idToken = map['id_token'] as String?;
    _refreshToken = map['refresh_token'] as String? ?? _refreshToken;
    _uid = map['user_id'] as String? ?? _uid;
    _idTokenExpiry = DateTime.now().add(
      Duration(seconds: int.tryParse('${map['expires_in']}') ?? 3600),
    );
    if (_idToken == null) throw const AuthException('no-session');
    await _persist();
    return _idToken!;
  }

  @override
  Future<String?> sendPasswordReset(String email) async {
    try {
      final res = await _http
          .post(
            Uri.parse(
                '$_identityBase/accounts:sendOobCode?key=${AppConfig.firebaseApiKey}'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'requestType': 'PASSWORD_RESET',
              'email': email.trim(),
            }),
          )
          .timeout(const Duration(seconds: 20));
      _decode(res);
      return null;
    } on AuthException catch (e) {
      return e.code;
    } catch (_) {
      return 'unknown';
    }
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> map = const {};
    try {
      final value = jsonDecode(res.body);
      if (value is Map<String, dynamic>) map = value;
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final error = map['error'];
      final message = error is Map ? '${error['message'] ?? ''}' : '';
      throw AuthException(_mapCode(message));
    }
    return map;
  }

  /// Identity Toolkit REST codes -> the FirebaseAuth codes the UI
  /// already understands.
  static String _mapCode(String message) {
    if (message.startsWith('EMAIL_NOT_FOUND')) return 'user-not-found';
    if (message.startsWith('INVALID_PASSWORD') ||
        message.startsWith('INVALID_LOGIN_CREDENTIALS')) {
      return 'wrong-password';
    }
    if (message.startsWith('INVALID_EMAIL')) return 'invalid-email';
    if (message.startsWith('USER_DISABLED')) return 'user-disabled';
    if (message.startsWith('TOO_MANY_ATTEMPTS')) {
      return 'too-many-requests';
    }
    if (message.startsWith('TOKEN_EXPIRED') ||
        message.startsWith('INVALID_REFRESH_TOKEN') ||
        message.startsWith('USER_NOT_FOUND')) {
      return 'user-token-expired';
    }
    return 'unknown';
  }
}
