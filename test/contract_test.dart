import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'package:argos_sdk/argos_sdk.dart';

/// A transport mock that behaves like the real ingestion service:
///  * requires X-API-Key and X-Environment-ID and never uses Authorization;
///  * requires payload.event.{type,method,path} and payload.actor.ip;
///  * returns 400 naming the missing field, or
///  * returns 403 with `verdict: BLOCK` for a malicious body.
class _StrictIngest {
  final List<http.Request> requests = [];
  Map<String, dynamic>? lastPayload;
  String? lastHeaderError;

  http.Client client() => MockClient((req) async {
        requests.add(req);
        if (!req.url.path.endsWith('/ingest')) {
          // Spec/env bootstrap calls.
          if (req.url.path.endsWith('/me')) {
            return http.Response(
              jsonEncode({'environment_id': '00000000-0000-0000-0000-000000000000'}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{}', 200);
        }

        lastHeaderError = _checkHeaders(req);
        if (lastHeaderError != null) {
          return http.Response(
            jsonEncode({'error': lastHeaderError}),
            400,
            headers: {'content-type': 'application/json'},
          );
        }

        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final payload = body['payload'];
        final metadata = body['metadata'];
        final missing = _missingField(payload, metadata);
        if (missing != null) {
          return http.Response(
            jsonEncode({'error': 'missing required field: $missing'}),
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        lastPayload = Map<String, dynamic>.from(payload as Map);

        final text = jsonEncode(payload);
        if (text.contains('<script') ||
            text.toLowerCase().contains('drop table')) {
          return http.Response(
            jsonEncode({
              'verdict': 'BLOCK',
              'anomaly_score': 0.97,
              'event_id': 'evt_block',
              'reason': 'xss detected',
            }),
            403,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'verdict': 'ALLOW',
            'anomaly_score': 0.01,
            'event_id': 'evt_allow',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

  String? _checkHeaders(http.Request req) {
    if (req.headers['authorization'] != null) {
      return 'Authorization must not be used';
    }
    if ((req.headers['x-api-key'] ?? '').isEmpty) return 'missing X-API-Key';
    if ((req.headers['x-environment-id'] ?? '').isEmpty) {
      return 'missing X-Environment-ID';
    }
    return null;
  }

  String? _missingField(Object? payload, Object? metadata) {
    if (payload is! Map) return 'payload';
    if (metadata is! Map || (metadata['env_id'] ?? '').toString().isEmpty) {
      return 'metadata.env_id';
    }
    final event = payload['event'];
    if (event is! Map) return 'event.type';
    for (final field in ['type', 'method', 'path']) {
      if ((event[field] ?? '').toString().isEmpty) return 'event.$field';
    }
    final actor = payload['actor'];
    if (actor is! Map || (actor['ip'] ?? '').toString().isEmpty) {
      return 'actor.ip';
    }
    return null;
  }
}

ArgosClient _client(http.Client client) => ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        environmentId: '00000000-0000-0000-0000-000000000000',
        maxRetries: 0,
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: client,
    );

void main() {
  group('Contract — headers', () {
    test('sends X-API-Key and X-Environment-ID, never Authorization', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      await client.ingest({
        'event_type': 'login',
        'user_id': 'u1',
        'ip': '198.51.100.10',
      });

      expect(strict.lastHeaderError, isNull);
      final req = strict.requests.lastWhere((r) => r.url.path.endsWith('/ingest'));
      expect(req.headers['x-api-key'], 'test-key');
      expect(req.headers['x-environment-id'],
          '00000000-0000-0000-0000-000000000000');
      expect(req.headers.containsKey('authorization'), isFalse);
      client.close();
    });
  });

  group('Contract — flat event normalisation', () {
    test('wraps event_type into the v2 event/actor/data shape', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      await client.ingest({
        'event_type': 'login',
        'user_id': 'u1',
        'ip': '198.51.100.11',
        'user_agent': 'contract-test',
      });

      final payload = strict.lastPayload!;
      expect(payload['schema_version'], 2);
      final event = payload['event'] as Map;
      expect(event['type'], 'login');
      expect(event['method'], 'POST'); // sensible default
      expect(event['path'], '/'); // sensible default
      expect(event['timestamp'], isNotEmpty);
      final actor = payload['actor'] as Map;
      expect(actor['ip'], '198.51.100.11');
      expect(actor['user_id'], 'u1');
      expect(actor['ua'], 'contract-test');
      client.close();
    });

    test('passes an already-structured v2 event through', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      await client.ingest({
        'schema_version': 2,
        'event': {'type': 'purchase', 'method': 'POST', 'path': '/pay'},
        'actor': {'ip': '198.51.100.12', 'user_id': 'u2'},
        'data': {'body': '{"amount":10}'},
      });

      final payload = strict.lastPayload!;
      expect((payload['event'] as Map)['type'], 'purchase');
      expect((payload['actor'] as Map)['ip'], '198.51.100.12');
      client.close();
    });
  });

  group('Contract — BLOCK response', () {
    test('surfaces a top-level verdict:BLOCK 403 as a block', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      final event = await client.ingest({
        'event_type': 'login',
        'ip': '198.51.100.13',
        'body': '<script>alert(1)</script>',
      });

      expect(event.verdict, 'BLOCK');
      expect(event.isBlocked, isTrue);
      expect(event.blockReason, 'xss detected');
      expect(event.anomalyScore, 0.97);
      client.close();
    });
  });

  group('Contract — client-side rejection', () {
    test('rejects a flat event without event_type before sending', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      await expectLater(
        () => client.ingest({'user_id': 'u1'}),
        throwsA(isA<ArgosValidationError>().having(
          (e) => e.message,
          'message',
          contains('event.type'),
        )),
      );
      expect(strict.requests.where((r) => r.url.path.endsWith('/ingest')),
          isEmpty);
      client.close();
    });

    test('names the missing field in a malformed structured event', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      await expectLater(
        () => client.ingest({
          'event': {'method': 'POST', 'path': '/'},
          'actor': {'ip': '198.51.100.14'},
        }),
        throwsA(isA<ArgosValidationError>().having(
          (e) => e.message,
          'message',
          contains('event.type'),
        )),
      );
      client.close();
    });

    test('names actor.ip when it cannot be derived', () async {
      final strict = _StrictIngest();
      final client = _client(strict.client());

      await expectLater(
        () => client.ingest({
          'event': {'type': 'login', 'method': 'POST', 'path': '/'},
        }),
        throwsA(isA<ArgosValidationError>().having(
          (e) => e.message,
          'message',
          contains('actor.ip'),
        )),
      );
      client.close();
    });
  });
}
