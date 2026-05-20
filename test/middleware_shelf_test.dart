import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'package:argos_sdk/src/composition/argos_client.dart';
import 'package:argos_sdk/src/domain/configuration/argos_config.dart';
import 'package:argos_sdk/src/middleware/shelf_middleware.dart';

ArgosClient _allowClient() => ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        maxRetries: 0,
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: MockClient((req) async => http.Response(
            jsonEncode({'signal': 'ALLOW'}),
            200,
            headers: {'content-type': 'application/json'},
          )),
    );

ArgosClient _blockClient() => ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        maxRetries: 0,
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: MockClient((req) async => http.Response(
            jsonEncode({
              'signal': 'BLOCK',
              'decision': {'verdict': 'BLOCK', 'reason': 'xss detected'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          )),
    );

ArgosClient _errorClient() => ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        maxRetries: 0,
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: MockClient((_) async => http.Response('err', 500)),
    );

Handler _okHandler() =>
    (_) async => Response.ok('{"ok":true}', headers: {'content-type': 'application/json'});

Future<Response> _call(Middleware mw, Request req) async {
  return mw(_okHandler())(req);
}

Request _get(String path) =>
    Request('GET', Uri.parse('http://localhost$path'));

Request _post(String path, String body) => Request(
      'POST',
      Uri.parse('http://localhost$path'),
      body: body,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('Shelf middleware — sync mode', () {
    late ArgosClient allowClient;
    late ArgosClient blockClient;
    late ArgosClient errorClient;

    setUp(() {
      allowClient = _allowClient();
      blockClient = _blockClient();
      errorClient = _errorClient();
    });

    tearDown(() {
      allowClient.close();
      blockClient.close();
      errorClient.close();
    });

    test('passes ALLOW requests through with 200', () async {
      final mw = createShelfMiddleware(allowClient, mode: MiddlewareMode.sync);
      final res = await _call(mw, _get('/api/test'));
      expect(res.statusCode, 200);
    });

    test('adds x-argos-verdict header on ALLOW', () async {
      final mw = createShelfMiddleware(allowClient, mode: MiddlewareMode.sync);
      final res = await _call(mw, _get('/api/test'));
      expect(res.headers['x-argos-verdict'], 'ALLOW');
    });

    test('blocks request with 403 on BLOCK verdict', () async {
      final mw = createShelfMiddleware(blockClient, mode: MiddlewareMode.sync);
      final res = await _call(mw, _get('/api/test'));
      expect(res.statusCode, 403);
      final body = jsonDecode(await res.readAsString());
      expect(body['reason'], 'xss detected');
    });

    test('blocked response has x-argos-verdict: BLOCK', () async {
      final mw = createShelfMiddleware(blockClient, mode: MiddlewareMode.sync);
      final res = await _call(mw, _get('/api/test'));
      expect(res.headers['x-argos-verdict'], 'BLOCK');
    });

    test('skips excluded path /health', () async {
      var ingested = false;
      final client = ArgosClient(
        ArgosConfig(
          apiKey: 'k',
          baseUrl: 'http://localhost',
          maxRetries: 0,
          flushInterval: const Duration(hours: 1),
        ),
        httpClient: MockClient((_) async {
          ingested = true;
          return http.Response('{}', 200);
        }),
      );
      final mw = createShelfMiddleware(client, mode: MiddlewareMode.sync);
      final res = await _call(mw, _get('/health'));
      expect(res.statusCode, 200);
      expect(ingested, isFalse);
      client.close();
    });

    test('skips /favicon.ico', () async {
      var ingested = false;
      final client = ArgosClient(
        ArgosConfig(
          apiKey: 'k',
          baseUrl: 'http://localhost',
          maxRetries: 0,
          flushInterval: const Duration(hours: 1),
        ),
        httpClient: MockClient((_) async {
          ingested = true;
          return http.Response('{}', 200);
        }),
      );
      final mw = createShelfMiddleware(client, mode: MiddlewareMode.sync);
      await _call(mw, _get('/favicon.ico'));
      expect(ingested, isFalse);
      client.close();
    });

    test('fails open on Argos error (500) — returns 200', () async {
      final mw = createShelfMiddleware(errorClient, mode: MiddlewareMode.sync);
      final res = await _call(mw, _get('/api/test'));
      expect(res.statusCode, 200);
    });

    test('POST body is forwarded to downstream handler', () async {
      const payload = '{"text":"hello"}';
      String? receivedBody;
      Future<Response> handler(Request req) async {
        receivedBody = await req.readAsString();
        return Response.ok('ok');
      }
      final mw = createShelfMiddleware(allowClient, mode: MiddlewareMode.sync);
      await mw(handler)(_post('/api/todos', payload));
      expect(receivedBody, payload);
    });
  });

  group('Shelf middleware — async mode', () {
    late ArgosClient client;

    setUp(() {
      client = ArgosClient(
        ArgosConfig(
          apiKey: 'k',
          baseUrl: 'http://localhost',
          maxRetries: 0,
          flushInterval: const Duration(hours: 1),
        ),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
    });

    tearDown(() => client.close());

    test('always returns 200', () async {
      final mw = createShelfMiddleware(client, mode: MiddlewareMode.async_);
      final res = await _call(mw, _get('/api/test'));
      expect(res.statusCode, 200);
    });

    test('adds x-argos-verdict: allow and x-argos-reason: async_pending', () async {
      final mw = createShelfMiddleware(client, mode: MiddlewareMode.async_);
      final res = await _call(mw, _get('/api/test'));
      expect(res.headers['x-argos-verdict'], 'allow');
      expect(res.headers['x-argos-reason'], 'async_pending');
    });
  });
}
