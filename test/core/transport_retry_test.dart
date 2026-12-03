import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'package:argos_sdk/argos_sdk.dart';

const _payload = <String, dynamic>{
  'event': <String, dynamic>{
    'type': 'login',
    'method': 'POST',
    'path': '/login',
  },
  'actor': <String, dynamic>{'ip': '203.0.113.5', 'user_id': 'u1'},
  'data': <String, dynamic>{},
};

ArgosClient _client(
  http.Client httpClient, {
  int maxRetries = 2,
}) =>
    ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        maxRetries: maxRetries,
        retryBaseDelay: const Duration(milliseconds: 1),
        retryJitter: false,
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: httpClient,
    );

void main() {
  group('HttpArgosTransport retry', () {
    test('retries 5xx and succeeds on the third attempt', () async {
      var ingestCalls = 0;
      final client = _client(MockClient((req) async {
        if (!req.url.path.endsWith('/ingest')) {
          return http.Response('{}', 200);
        }
        ingestCalls++;
        if (ingestCalls < 3) return http.Response('boom', 500);
        return http.Response(
          jsonEncode({'signal': 'ALLOW'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }));

      final event = await client.ingest(_payload);
      expect(event.signal, 'ALLOW');
      expect(ingestCalls, 3);
      client.close();
    });

    test('gives up after maxRetries + 1 attempts', () async {
      var ingestCalls = 0;
      final client = _client(MockClient((req) async {
        if (!req.url.path.endsWith('/ingest')) {
          return http.Response('{}', 200);
        }
        ingestCalls++;
        return http.Response('boom', 500);
      }));

      await expectLater(
        () => client.ingest(_payload),
        throwsA(isA<ArgosServerError>()),
      );
      expect(ingestCalls, 3); // 1 initial + 2 retries
      client.close();
    });

    test('does not retry a 404', () async {
      var ingestCalls = 0;
      final client = _client(MockClient((req) async {
        if (!req.url.path.endsWith('/ingest')) {
          return http.Response('{}', 200);
        }
        ingestCalls++;
        return http.Response('nope', 404);
      }));

      await expectLater(
        () => client.ingest(_payload),
        throwsA(isA<ArgosHttpError>()),
      );
      expect(ingestCalls, 1);
      client.close();
    });
  });
}
