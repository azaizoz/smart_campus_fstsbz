import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/services/api_client.dart';
import 'package:mon_campus/features/cours/cours_provider.dart';

void main() {
  group('retryCoursFetch (cold-start regression)', () {
    test('retries once after a 5xx and succeeds', () async {
      var calls = 0;
      final waits = <Duration>[];
      final result = await retryCoursFetch(
        () async {
          calls++;
          if (calls == 1) throw const ApiException(503, 'cold start');
          return 'ok';
        },
        wait: (d) async => waits.add(d),
      );
      expect(result, 'ok');
      expect(calls, 2);
      expect(waits, [const Duration(seconds: 2)]);
    });

    test('retries once after timeout / network errors', () async {
      for (final error in [
        TimeoutException('slow'),
        const SocketException('down')
      ]) {
        var calls = 0;
        final result = await retryCoursFetch(
          () async {
            calls++;
            if (calls == 1) throw error;
            return calls;
          },
          wait: (_) async {},
        );
        expect(result, 2);
      }
    });

    test('does not retry client errors', () async {
      var calls = 0;
      await expectLater(
        retryCoursFetch(
          () async {
            calls++;
            throw const ApiException(403, 'forbidden');
          },
          wait: (_) async {},
        ),
        throwsA(isA<ApiException>()),
      );
      expect(calls, 1);
    });

    test('gives up after the single retry', () async {
      var calls = 0;
      await expectLater(
        retryCoursFetch(
          () async {
            calls++;
            throw const ApiException(502, 'bad gateway');
          },
          wait: (_) async {},
        ),
        throwsA(isA<ApiException>()),
      );
      expect(calls, 2);
    });
  });

  group('cours list cache', () {
    test('round-trips items and keys are per account + course', () {
      const item = CoursPdf(
        id: 'pdf1',
        courseId: 'si2-conception',
        professorId: 'prof1',
        professorName: 'Hela Ltifi',
        title: 'Chapitre 1',
        fileName: 'ch1.pdf',
        sizeBytes: 123,
        pages: 55,
        textExtracted: true,
        status: 'published',
        groupIds: ['grp-si2-g1'],
      );
      final decoded = decodeCoursCache(encodeCoursCache([item]));
      expect(decoded.single.id, 'pdf1');
      expect(decoded.single.title, 'Chapitre 1');
      expect(decoded.single.pages, 55);
      expect(decoded.single.groupIds, ['grp-si2-g1']);
      expect(coursListCacheKey('uidA', 'c1'),
          isNot(coursListCacheKey('uidB', 'c1')));
      expect(coursListCacheKey('uidA', 'c1'),
          isNot(coursListCacheKey('uidA', 'c2')));
      expect(decodeCoursCache('not json'), isEmpty);
      expect(decodeCoursCache(null), isEmpty);
    });
  });
}
