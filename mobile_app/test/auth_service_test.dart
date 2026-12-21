import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mon_campus/core/services/auth_service.dart';

RestAuthService _service(
  Future<http.Response> Function(http.Request) handler, {
  Map<String, String>? store,
}) {
  return RestAuthService(
    httpClient: MockClient(handler),
    persistSession: (value) async => store?['session'] = value,
    readSession: () async => store?['session'],
    clearSession: () async => store?.remove('session'),
  );
}

void main() {
  group('RestAuthService (Linux Identity Toolkit)', () {
    test('signIn stores uid + refresh token and caches the ID token',
        () async {
      final store = <String, String>{};
      final auth = _service((request) async {
        expect(request.url.path, contains('accounts:signInWithPassword'));
        return http.Response(
          jsonEncode({
            'localId': 'uid-1',
            'idToken': 'id-token-1',
            'refreshToken': 'refresh-1',
            'expiresIn': '3600',
          }),
          200,
        );
      }, store: store);

      await auth.signIn('student@moncampus.local', 'secret');
      expect(auth.uid, 'uid-1');
      expect(auth.isSignedIn, isTrue);
      expect(await auth.idToken(), 'id-token-1');
      final saved = jsonDecode(store['session']!) as Map<String, dynamic>;
      expect(saved['uid'], 'uid-1');
      expect(saved['refreshToken'], 'refresh-1');
    });

    test('expired ID token refreshes via securetoken and re-persists',
        () async {
      final store = <String, String>{};
      var calls = 0;
      final auth = _service((request) async {
        calls++;
        if (request.url.path.contains('signInWithPassword')) {
          return http.Response(
            jsonEncode({
              'localId': 'uid-1',
              'idToken': 'old-token',
              'refreshToken': 'refresh-1',
              'expiresIn': '0',
            }),
            200,
          );
        }
        expect(request.url.path, contains('/token'));
        expect(request.body, contains('grant_type=refresh_token'));
        return http.Response(
          jsonEncode({
            'id_token': 'new-token',
            'refresh_token': 'refresh-2',
            'user_id': 'uid-1',
            'expires_in': '3600',
          }),
          200,
        );
      }, store: store);

      await auth.signIn('student@moncampus.local', 'secret');
      expect(await auth.idToken(), 'new-token');
      expect(calls, 2);
      final saved = jsonDecode(store['session']!) as Map<String, dynamic>;
      expect(saved['refreshToken'], 'refresh-2');
    });

    test('restore reloads the persisted session', () async {
      final store = {
        'session': jsonEncode({'uid': 'uid-9', 'refreshToken': 'r9'}),
      };
      final auth = _service(
        (request) async => http.Response('{}', 500),
        store: store,
      );
      await auth.restore();
      expect(auth.uid, 'uid-9');
      expect(auth.isSignedIn, isTrue);
    });

    test('REST error codes map to FirebaseAuth-style codes', () async {
      final auth = _service((request) async {
        return http.Response(
          jsonEncode({
            'error': {'message': 'INVALID_LOGIN_CREDENTIALS'},
          }),
          400,
        );
      });
      await expectLater(
        auth.signIn('student@moncampus.local', 'wrong'),
        throwsA(isA<AuthException>()
            .having((e) => e.code, 'code', 'wrong-password')),
      );
      expect(auth.isSignedIn, isFalse);
    });

    test('password reset returns null on success, code on failure',
        () async {
      final ok = _service((request) async {
        expect(request.url.path, contains('accounts:sendOobCode'));
        return http.Response(jsonEncode({'email': 'a@b.tn'}), 200);
      });
      expect(await ok.sendPasswordReset('a@b.tn'), isNull);

      final bad = _service((request) async {
        return http.Response(
          jsonEncode({
            'error': {'message': 'EMAIL_NOT_FOUND'},
          }),
          400,
        );
      });
      expect(await bad.sendPasswordReset('a@b.tn'), 'user-not-found');
    });

    test('signOut clears the stored session', () async {
      final store = <String, String>{};
      final auth = _service((request) async {
        return http.Response(
          jsonEncode({
            'localId': 'uid-1',
            'idToken': 't',
            'refreshToken': 'r',
            'expiresIn': '3600',
          }),
          200,
        );
      }, store: store);
      await auth.signIn('student@moncampus.local', 'secret');
      await auth.signOut();
      expect(auth.isSignedIn, isFalse);
      expect(store.containsKey('session'), isFalse);
    });
  });
}
