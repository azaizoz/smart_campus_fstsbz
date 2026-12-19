import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mon_campus/core/services/api_client.dart';

void main() {
  test('401 force-refreshes token and retries once', () async {
    final forceFlags = <bool>[];
    final authHeaders = <String?>[];
    var calls = 0;
    final client = ApiClient(
      httpClient: MockClient((request) async {
        calls++;
        authHeaders.add(request.headers['Authorization']);
        if (calls == 1) {
          return http.Response(
            jsonEncode({'message': 'Invalid or expired Firebase ID token.'}),
            401,
          );
        }
        return http.Response(jsonEncode({'tickets': []}), 200);
      }),
      tokenProvider: (forceRefresh) async {
        forceFlags.add(forceRefresh);
        return forceRefresh ? 'fresh-token' : 'stale-token';
      },
    );

    final result = await client.getJson('/support/tickets');

    expect(result['tickets'], isEmpty);
    expect(calls, 2);
    expect(forceFlags, [false, true]);
    expect(authHeaders, ['Bearer stale-token', 'Bearer fresh-token']);
  });

  test('persistent 401 becomes a friendly session message', () async {
    var calls = 0;
    final client = ApiClient(
      httpClient: MockClient((request) async {
        calls++;
        return http.Response(
          jsonEncode({'message': 'Invalid or expired Firebase ID token.'}),
          401,
        );
      }),
      tokenProvider: (forceRefresh) async =>
          forceRefresh ? 'fresh-token' : 'stale-token',
    );

    Object? caught;
    try {
      await client.getJson('/support/tickets');
    } catch (e) {
      caught = e;
    }

    expect(calls, 2);
    expect(caught, isA<ApiException>());
    final message = friendlyErrorMessage(caught!, isAr: false);
    expect(message, contains('session a expiré'));
    expect(message, isNot(contains('ApiException')));
    expect(message, isNot(contains('Firebase')));
    expect(friendlyErrorMessage(caught, isAr: true), contains('الجلسة'));
  });
}
