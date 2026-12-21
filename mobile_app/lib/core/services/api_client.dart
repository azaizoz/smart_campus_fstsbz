import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Converts any failure into a short user-facing message. Raw exception
/// text (ApiException, SocketException, Firebase errors...) must never
/// be shown in the UI.
String friendlyErrorMessage(Object error, {required bool isAr}) {
  if (error is ApiException) {
    switch (error.statusCode) {
      case 401:
        return isAr
            ? 'انتهت الجلسة متاعك. عاود ادخل وجرّب مرة أخرى.'
            : 'Ta session a expiré. Reconnecte-toi puis réessaie.';
      case 403:
        return isAr
            ? 'ما عندكش الصلاحية باش تعمل العملية هذي.'
            : "Tu n'as pas l'autorisation de faire cette action.";
      case 404:
        return isAr
            ? 'الحاجة اللي تلوج عليها ما لقيناهاش.'
            : "L'élément demandé est introuvable.";
      case 409:
        return isAr
            ? 'العملية هذي ما عادش تنجم تتعمل توا. حدّث الصفحة وجرّب مرة أخرى.'
            : "Cette action n'est plus possible. Actualise puis réessaie.";
      case 413:
        return isAr
            ? 'الملف كبير برشا. اختار ملف أصغر وجرّب مرة أخرى.'
            : 'Le fichier est trop volumineux. Choisis un fichier plus petit puis réessaie.';
      case 429:
        return isAr
            ? 'عملت برشا محاولات في وقت قصير. استنى شوية وجرّب مرة أخرى.'
            : 'Trop de tentatives en peu de temps. Attends un instant puis réessaie.';
      case 400:
      case 422:
        return isAr
            ? 'تحقق من المعلومات اللي دخلتها وجرّب مرة أخرى.'
            : 'Vérifie les informations saisies puis réessaie.';
      default:
        if (error.statusCode >= 500) {
          return isAr
              ? 'الخدمة ما هيش متاحة توا. جرّب مرة أخرى بعد شوية.'
              : 'Le service est momentanément indisponible. Réessaie dans un instant.';
        }
    }
  }
  if (error is TimeoutException ||
      error is SocketException ||
      error is http.ClientException) {
    return isAr
        ? 'تعذّر الاتصال بالخدمة. تحقق من الـ connexion وجرّب مرة أخرى.'
        : 'Impossible de joindre le service. Vérifie ta connexion puis réessaie.';
  }
  if (error is FirebaseAuthException) {
    return isAr
        ? 'انتهت الجلسة متاعك. عاود ادخل وجرّب مرة أخرى.'
        : 'Ta session a expiré. Reconnecte-toi puis réessaie.';
  }
  return isAr
      ? 'صارت مشكلة. جرّب مرة أخرى.'
      : 'Une erreur est survenue. Réessaie.';
}

typedef AuthTokenProvider = Future<String?> Function(bool forceRefresh);

class ApiClient {
  ApiClient({http.Client? httpClient, AuthTokenProvider? tokenProvider})
      : _httpClient = httpClient ?? http.Client(),
        _tokenProvider = tokenProvider;

  final http.Client _httpClient;
  final AuthTokenProvider? _tokenProvider;

  /// In-flight GET dedupe + short cache: screens re-entering or several
  /// providers asking the same path at once share one request. Any
  /// write clears the cache so fresh data is never masked.
  final _getInFlight = <String, Future<Map<String, dynamic>>>{};
  final _getCache = <String, (DateTime, Map<String, dynamic>)>{};
  static const _getCacheTtl = Duration(seconds: 10);

  void _invalidateGetCache() => _getCache.clear();

  Future<Map<String, dynamic>> getJson(String path,
      {Duration timeout = const Duration(seconds: 10)}) {
    final cached = _getCache[path];
    if (cached != null && DateTime.now().difference(cached.$1) < _getCacheTtl) {
      return Future.value(cached.$2);
    }
    final inFlight = _getInFlight[path];
    if (inFlight != null) return inFlight;
    final future = () async {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
      final res = await _sendAuthenticated(
        (headers) => _httpClient.get(uri, headers: headers).timeout(timeout),
      );
      final decoded = _decode(res);
      _getCache[path] = (DateTime.now(), decoded);
      return decoded;
    }();
    _getInFlight[path] = future;
    future.then((_) {
      _getInFlight.remove(path);
    }, onError: (_) {
      _getInFlight.remove(path);
    });
    return future;
  }

  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 10)}) async {
    _invalidateGetCache();
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final encodedBody = jsonEncode(body);
    final res = await _sendAuthenticated(
      (headers) => _httpClient
          .post(uri, headers: headers, body: encodedBody)
          .timeout(timeout),
    );
    return _decode(res);
  }

  /// POST without a Firebase token — for public endpoints only
  /// (e.g. POST /auth/register, GET /auth/reference). Authenticated
  /// calls must keep using postJson/getJson.
  Future<Map<String, dynamic>> publicPostJson(
      String path, Map<String, dynamic> body) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _httpClient
        .post(uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    return _decode(res);
  }

  /// GET without a Firebase token — for public endpoints only.
  Future<Map<String, dynamic>> publicGetJson(String path) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _httpClient.get(uri, headers: {
      'Content-Type': 'application/json'
    }).timeout(const Duration(seconds: 10));
    return _decode(res);
  }

  Future<Map<String, dynamic>> putJson(String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 10)}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final encodedBody = jsonEncode(body);
    final res = await _sendAuthenticated(
      (headers) => _httpClient
          .put(uri, headers: headers, body: encodedBody)
          .timeout(timeout),
    );
    return _decode(res);
  }

  Future<Map<String, dynamic>> patchJson(String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 10)}) async {
    _invalidateGetCache();
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final encodedBody = jsonEncode(body);
    final res = await _sendAuthenticated(
      (headers) => _httpClient
          .patch(uri, headers: headers, body: encodedBody)
          .timeout(timeout),
    );
    return _decode(res);
  }

  Future<Map<String, dynamic>> deleteJson(String path) async {
    _invalidateGetCache();
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _sendAuthenticated(
      (headers) => _httpClient
          .delete(uri, headers: headers)
          .timeout(const Duration(seconds: 10)),
    );
    return _decode(res);
  }

  /// Authenticated GET returning raw bytes (PDF download).
  Future<Uint8List> getBytes(String path) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _sendAuthenticated(
      (headers) => _httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 60)),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, 'Download failed');
    }
    return res.bodyBytes;
  }

  /// Authenticated multipart POST (professor PDF upload) with
  /// upload progress 0..1 counted on the file stream.
  Future<Map<String, dynamic>> uploadMultipart(
    String path, {
    required Map<String, String> fields,
    required String filePath,
    required String fileName,
    void Function(double progress)? onProgress,
  }) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final file = File(filePath);
    final total = await file.length();

    Future<http.Response> send(Map<String, String> headers) async {
      var sent = 0;
      final stream = file.openRead().map((chunk) {
        sent += chunk.length;
        if (total > 0) onProgress?.call(sent / total);
        return chunk;
      });
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = headers['Authorization']!
        ..fields.addAll(fields)
        ..files.add(http.MultipartFile(
          'file',
          stream,
          total,
          filename: fileName,
        ));
      final streamed =
          await _httpClient.send(request).timeout(const Duration(minutes: 5));
      return http.Response.fromStream(streamed);
    }

    final res = await _sendAuthenticated(send);
    return _decode(res);
  }

  /// Firebase ID tokens expire after about an hour. `getIdToken()` may
  /// hand back the cached (just-expired) token, so a 401 triggers one
  /// forced refresh and one transparent retry of the same request.
  Future<http.Response> _sendAuthenticated(
    Future<http.Response> Function(Map<String, String> headers) send,
  ) async {
    var res = await send(await _authHeaders(forceRefresh: false));
    if (res.statusCode != 401) return res;
    res = await send(await _authHeaders(forceRefresh: true));
    return res;
  }

  Future<Map<String, String>> _authHeaders({required bool forceRefresh}) async {
    String? token;
    try {
      if (_tokenProvider != null) {
        token = await _tokenProvider(forceRefresh);
      } else {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          throw const ApiException(401, 'Not authenticated');
        }
        token = await user.getIdToken(forceRefresh);
      }
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(401, 'Session expired');
    }
    if (token == null || token.isEmpty) {
      throw const ApiException(401, 'Not authenticated');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> decoded = const {};
    try {
      final value = jsonDecode(res.body);
      if (value is Map<String, dynamic>) decoded = value;
    } catch (_) {
      // A non-JSON error page must not leak a FormatException to the UI.
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(
        res.statusCode,
        decoded['message'] as String? ??
            decoded['error'] as String? ??
            'Request failed',
      );
    }
    return decoded;
  }
}
