import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'package:argos_sdk/src/composition/argos_client.dart';
import 'package:argos_sdk/src/domain/configuration/argos_config.dart';
import 'package:argos_sdk/src/domain/errors/errors.dart';

const _payload = <String, dynamic>{'event': <String, dynamic>{}, 'actor': <String, dynamic>{}, 'data': <String, dynamic>{}};

ArgosClient _makeClient(
  http.Client httpClient, {
  bool autoBlock = false,
}) =>
    ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        autoBlockOnBlock: autoBlock,
        maxRetries: 0,
        timeout: const Duration(seconds: 5),
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: httpClient,
    );

void main() {
  group('ArgosClient.ingest', () {
    test('returns event on ALLOW signal', () async {
      final client = _makeClient(MockClient((req) async => http.Response(
            jsonEncode({'signal': 'ALLOW', 'id': 'evt-1'}),
            200,
            headers: {'content-type': 'application/json'},
          )));

      final event = await client.ingest(_payload);
      expect(event.signal, 'ALLOW');
      expect(event.isBlocked, isFalse);
      client.close();
    });

    test('returns BLOCK event on 403 from /ingest', () async {
      final client = _makeClient(MockClient((req) async => http.Response(
            jsonEncode({'signal': 'BLOCK', 'decision': <String, dynamic>{'reason': 'xss'}}),
            403,
            headers: {'content-type': 'application/json'},
          )));

      final event = await client.ingest(_payload);
      expect(event.isBlocked, isTrue);
      client.close();
    });

    test('returns empty event on empty 200 body (fail-open)', () async {
      final client = _makeClient(MockClient((req) async => http.Response('', 200)));

      final event = await client.ingest(_payload);
      expect(event.isBlocked, isFalse);
      client.close();
    });

    test('returns unknown event on unrecognised JSON (fail-open)', () async {
      final client = _makeClient(MockClient((req) async => http.Response(
            jsonEncode({'status': 'ok'}),
            200,
            headers: {'content-type': 'application/json'},
          )));

      final event = await client.ingest(_payload);
      expect(event.isBlocked, isFalse);
      client.close();
    });

    test('throws ArgosAuthenticationError on 401', () async {
      final client = _makeClient(MockClient((req) async => http.Response('Unauthorized', 401)));

      expect(
        () => client.ingest(_payload),
        throwsA(isA<ArgosAuthenticationError>()),
      );
      client.close();
    });

    test('throws ArgosCircuitOpenError when circuit is open', () async {
      final cfg = ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        maxRetries: 0,
        circuitBreakerThreshold: 2,
        flushInterval: const Duration(hours: 1),
      );
      final c2 = ArgosClient(
        cfg,
        httpClient: MockClient((_) async => http.Response('err', 500)),
      );

      try { await c2.ingest(_payload); } catch (_) {}
      try { await c2.ingest(_payload); } catch (_) {}

      expect(
        () => c2.ingest(_payload),
        throwsA(isA<ArgosCircuitOpenError>()),
      );
      c2.close();
    });
  });

  group('normalizeVerdict', () {
    late ArgosClient client;
    setUp(() {
      client = _makeClient(MockClient((_) async => http.Response('{}', 200)));
    });
    tearDown(() => client.close());

    test('reads signal field', () {
      expect(client.normalizeVerdict({'signal': 'allow'}), 'ALLOW');
    });

    test('reads verdict field', () {
      expect(client.normalizeVerdict({'verdict': 'block'}), 'BLOCK');
    });

    test('reads decision.verdict', () {
      expect(client.normalizeVerdict({'decision': <String, dynamic>{'verdict': 'Block'}}), 'BLOCK');
    });

    test('returns empty string on empty map', () {
      expect(client.normalizeVerdict(<String, dynamic>{}), '');
    });
  });

  group('isBlocked / isUserBlocked', () {
    test('returns cached result without HTTP call on second check', () async {
      var calls = 0;
      final client = _makeClient(MockClient((req) async {
        // Only count blocklist-check requests; spec validator hits a different path.
        if (req.url.path.contains('/admin/blocklist/ip/check')) {
          calls++;
          return http.Response(
            jsonEncode({'blocked': true, 'reason': 'banned'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('', 404);
      }));

      await client.isBlocked('1.2.3.4');
      await client.isBlocked('1.2.3.4');
      expect(calls, 1);
      client.close();
    });
  });
}
