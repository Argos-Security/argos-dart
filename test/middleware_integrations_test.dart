// Proves the framework adapters that are *not* Shelf: Dart Frog, Conduit,
// Alfred, Serverpod, Appwrite and Firebase. Shelf itself is covered by
// middleware_shelf_test.dart.
//
// The adapters are deliberately written against `dynamic` framework objects so
// the SDK does not need conduit/alfred/serverpod in its own dependency graph.
// The fakes below implement exactly the surface each adapter touches.

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'package:argos_sdk/argos_sdk.dart';

ArgosClient _client({required bool block}) => ArgosClient(
      ArgosConfig(
        apiKey: 'test-key',
        baseUrl: 'http://localhost',
        maxRetries: 0,
        flushInterval: const Duration(hours: 1),
      ),
      httpClient: MockClient((req) async {
        if (req.url.path.contains('/admin/blocklist')) {
          return http.Response(
            jsonEncode({'blocked': false}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode(block
              ? {
                  'signal': 'BLOCK',
                  'decision': {'verdict': 'BLOCK', 'reason': 'xss detected'},
                }
              : {'signal': 'ALLOW'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

// ─── Appwrite ──────────────────────────────────────────────────────────────

class _FakeAppwriteRes {
  int? lastStatus;
  Object? lastBody;

  Future<dynamic> json(Object body, [int status = 200]) async {
    lastBody = body;
    lastStatus = status;
    return body;
  }
}

class _FakeAppwriteReq {
  _FakeAppwriteReq({
    this.path = '/api/todos',
    Map<String, String>? headers,
    Map<String, String>? query,
  })  : headers = headers ?? const {},
        query = query ?? const {};

  final String path;
  final String method = 'POST';
  final String body = '{}';
  final Map<String, String> headers;
  final Map<String, String> query;
}

// ─── Serverpod ─────────────────────────────────────────────────────────────

class _FakeSession {
  final int? userId = null;
  final String endpointName = 'todo';
  final String methodName = 'create';
  final dynamic httpRequest = null;
}

// ─── Conduit ───────────────────────────────────────────────────────────────

class _FakeConduitHeaders {
  _FakeConduitHeaders(this._values);
  final Map<String, String> _values;
  String? value(String name) => _values[name.toLowerCase()];
}

class _FakeConduitBody {
  _FakeConduitBody(this._value);
  final String _value;
  Future<void> decode() async {}
  String asString() => _value;
}

class _FakeConduitRaw {
  _FakeConduitRaw({String path = '/api/todos'})
      : uri = Uri.parse('http://localhost$path');
  final Uri uri;
  final String method = 'POST';
  final _FakeConduitHeaders headers = _FakeConduitHeaders(const {});
  final dynamic connectionInfo = null;
}

class _FakeConduitRequest {
  _FakeConduitRequest({String path = '/api/todos'})
      : raw = _FakeConduitRaw(path: path),
        body = _FakeConduitBody('{}');
  final dynamic raw;
  final dynamic body;
}

void main() {
  group('Dart Frog adapter', () {
    late ArgosClient client;
    tearDown(() => client.close());

    test('delegates to the Shelf middleware and blocks on BLOCK', () async {
      client = _client(block: true);
      final mw = createArgosShelfMiddleware(client, mode: MiddlewareMode.sync);
      final res = await mw((_) async => Response.ok('ok'))(
        Request('GET', Uri.parse('http://localhost/api/test')),
      );
      expect(res.statusCode, 403);
      expect(res.headers['x-argos-verdict'], 'BLOCK');
    });
  });

  group('Firebase adapter', () {
    late ArgosClient client;
    tearDown(() => client.close());

    test('wraps a Shelf handler and blocks on BLOCK', () async {
      client = _client(block: true);
      final handler = createFirebaseHandler(
        client,
        (_) async => Response.ok('ok'),
        mode: MiddlewareMode.sync,
      );
      final res = await handler(Request('GET', Uri.parse('http://localhost/api/test')));
      expect(res.statusCode, 403);
    });

    test('passes ALLOW through unchanged', () async {
      client = _client(block: false);
      final handler = createFirebaseHandler(
        client,
        (_) async => Response.ok('hello'),
        mode: MiddlewareMode.sync,
      );
      final res = await handler(Request('GET', Uri.parse('http://localhost/api/test')));
      expect(res.statusCode, 200);
      expect(await res.readAsString(), 'hello');
    });
  });

  group('Appwrite adapter', () {
    late ArgosClient client;
    tearDown(() => client.close());

    test('returns 403 with reason on BLOCK', () async {
      client = _client(block: true);
      final res = _FakeAppwriteRes();
      final wrapped = wrapAppwriteHandler(
        client,
        (req, res) async => res.json({'ok': true}),
        mode: MiddlewareMode.sync,
      );
      await wrapped(_FakeAppwriteReq(), res);
      expect(res.lastStatus, 403);
      expect((res.lastBody! as Map)['reason'], 'xss detected');
    });

    test('calls the wrapped handler on ALLOW', () async {
      client = _client(block: false);
      final res = _FakeAppwriteRes();
      var called = false;
      final wrapped = wrapAppwriteHandler(
        client,
        (req, res) async {
          called = true;
          return res.json({'ok': true});
        },
        mode: MiddlewareMode.sync,
      );
      await wrapped(_FakeAppwriteReq(), res);
      expect(called, isTrue);
      expect(res.lastStatus, 200);
    });

    test('skips excluded paths without ingesting', () async {
      client = _client(block: true);
      final res = _FakeAppwriteRes();
      var called = false;
      final wrapped = wrapAppwriteHandler(
        client,
        (req, res) async {
          called = true;
          return res.json({'ok': true});
        },
        mode: MiddlewareMode.sync,
      );
      await wrapped(_FakeAppwriteReq(path: '/health'), res);
      expect(called, isTrue);
      expect(res.lastStatus, 200);
    });
  });

  group('Serverpod adapter', () {
    late ArgosClient client;
    tearDown(() => client.close());

    test('throws ArgosBlockedException on BLOCK', () async {
      client = _client(block: true);
      expect(
        () => argosCheckSession(client, _FakeSession(), mode: MiddlewareMode.sync),
        throwsA(isA<ArgosBlockedException>()),
      );
    });

    test('argosGuard runs the handler on ALLOW', () async {
      client = _client(block: false);
      final value = await argosGuard(
        client,
        _FakeSession(),
        () async => 42,
        mode: MiddlewareMode.sync,
      );
      expect(value, 42);
    });

    test('argosGuard does not run the handler on BLOCK', () async {
      client = _client(block: true);
      var ran = false;
      await expectLater(
        () => argosGuard(
          client,
          _FakeSession(),
          () async {
            ran = true;
            return 1;
          },
          mode: MiddlewareMode.sync,
        ),
        throwsA(isA<ArgosBlockedException>()),
      );
      expect(ran, isFalse);
    });
  });

  group('Conduit adapter', () {
    late ArgosClient client;
    tearDown(() => client.close());

    test('returns a 403 payload on BLOCK', () async {
      client = _client(block: true);
      final mw = ArgosConduitMiddleware(client, mode: MiddlewareMode.sync);
      final out = await mw.process(_FakeConduitRequest());
      expect(out, isNotNull);
      expect(out!['statusCode'], 403);
      expect((out['headers'] as Map)['x-argos-verdict'], 'BLOCK');
    });

    test('returns null (pass through) on ALLOW', () async {
      client = _client(block: false);
      final mw = ArgosConduitMiddleware(client, mode: MiddlewareMode.sync);
      final out = await mw.process(_FakeConduitRequest());
      expect(out, isNull);
    });

    test('skips excluded paths', () async {
      client = _client(block: true);
      final mw = ArgosConduitMiddleware(client, mode: MiddlewareMode.sync);
      final out = await mw.process(_FakeConduitRequest(path: '/health'));
      expect(out, isNull);
    });
  });

  group('Alfred adapter (loopback HttpServer)', () {
    test('blocks a BLOCK verdict with 403', () async {
      final client = _client(block: true);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final mw = createAlfredMiddleware(client, mode: MiddlewareMode.sync);
        await mw(req, req.response);
        try {
          req.response.write('ok');
          await req.response.close();
        } catch (_) {
          // Middleware already closed the response on BLOCK.
        }
      });

      final res = await HttpClient()
          .getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/test'))
          .then((r) => r.close());
      expect(res.statusCode, 403);
      expect(res.headers.value('x-argos-verdict'), 'BLOCK');
      await res.drain<void>();
      await server.close(force: true);
      client.close();
    });

    test('passes an ALLOW verdict through with 200', () async {
      final client = _client(block: false);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final mw = createAlfredMiddleware(client, mode: MiddlewareMode.sync);
        await mw(req, req.response);
        try {
          req.response.write('ok');
          await req.response.close();
        } catch (_) {}
      });

      final res = await HttpClient()
          .getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/test'))
          .then((r) => r.close());
      expect(res.statusCode, 200);
      expect(await res.transform(utf8.decoder).join(), 'ok');
      await server.close(force: true);
      client.close();
    });
  });
}
