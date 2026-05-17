import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'package:argos_sdk/src/validation/spec_validator.dart';

const _miniSpec = {
  'openapi': '3.0.0',
  'paths': {
    '/api/todos': {
      'get': {'summary': 'list'},
      'post': {
        'summary': 'create',
        'requestBody': {
          'content': {'application/json': <String, dynamic>{'schema': <String, dynamic>{}}},
        },
      },
    },
    '/api/todos/{id}': {
      'patch': {'summary': 'update'},
      'delete': {'summary': 'destroy'},
    },
  },
};

MockClient _mockSpecOk({Object? customSpec}) {
  return MockClient((req) async {
    if (req.url.path.endsWith('/api/v1/spec')) {
      return http.Response(
        jsonEncode({'spec': jsonEncode(customSpec ?? _miniSpec)}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('not found', 404);
  });
}

void main() {
  group('SpecValidator', () {
    test('initialize fetches and caches the spec', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      expect(v.isLoaded, isTrue);
      expect(v.pathCount, 2);
    });

    test('initialize swallows network errors (fail-open)', () async {
      final client = MockClient((_) async => throw Exception('connection refused'));
      final v = SpecValidator('http://localhost', 'k', httpClient: client);
      await v.initialize();
      expect(v.isLoaded, isFalse);
    });

    test('validate returns null when spec is not loaded and fetch fails', () async {
      final client = MockClient((_) async => http.Response('boom', 500));
      final v = SpecValidator('http://localhost', 'k', httpClient: client);
      final result = await v.validate(method: 'GET', path: '/api/todos');
      expect(result, isNull);
    });

    test('happy path: known route returns valid=true', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      final result = await v.validate(method: 'GET', path: '/api/todos');
      expect(result, isNotNull);
      expect(result!.valid, isTrue);
      expect(result.routeMatched, isTrue);
      expect(result.matchedPath, '/api/todos');
      expect(result.violations, isEmpty);
    });

    test('path with parameter matches /api/todos/{id}', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      final result = await v.validate(method: 'PATCH', path: '/api/todos/42');
      expect(result!.valid, isTrue);
      expect(result.matchedPath, '/api/todos/{id}');
    });

    test('unknown route reports UNKNOWN_ROUTE with severity 80', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      final result = await v.validate(method: 'GET', path: '/no/such/route');
      expect(result!.valid, isFalse);
      expect(result.routeMatched, isFalse);
      expect(result.violations.single.type, 'UNKNOWN_ROUTE');
      expect(result.violations.single.severity, 80);
    });

    test('method not allowed for known path reports UNKNOWN_ROUTE', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      final result = await v.validate(method: 'PUT', path: '/api/todos');
      expect(result!.valid, isFalse);
      expect(result.routeMatched, isTrue);
      expect(result.violations.single.type, 'UNKNOWN_ROUTE');
      expect(result.violations.single.message, contains('PUT'));
    });

    test('malformed JSON body reports INVALID_BODY with severity 50', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      final result = await v.validate(
        method: 'POST',
        path: '/api/todos',
        body: 'this is not json',
      );
      expect(result!.valid, isFalse);
      expect(result.routeMatched, isTrue);
      expect(result.violations.single.type, 'INVALID_BODY');
      expect(result.violations.single.severity, 50);
    });

    test('result.toJson produces the wire format expected by ingest', () async {
      final v = SpecValidator('http://localhost', 'k', httpClient: _mockSpecOk());
      await v.initialize();
      final result = await v.validate(method: 'GET', path: '/api/todos');
      final json = result!.toJson();
      expect(json['valid'], isTrue);
      expect(json['route_matched'], isTrue);
      expect(json['matched_path'], '/api/todos');
      expect(json['violations'], isEmpty);
    });

    test('cache refreshes after TTL elapses', () async {
      var calls = 0;
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/api/v1/spec')) {
          calls++;
          return http.Response(
            jsonEncode({'spec': jsonEncode(_miniSpec)}),
            200,
          );
        }
        return http.Response('', 404);
      });
      final v = SpecValidator(
        'http://localhost',
        'k',
        httpClient: client,
        ttl: const Duration(milliseconds: 30),
      );
      await v.initialize();
      expect(calls, 1);

      // Within TTL — no refresh
      await v.validate(method: 'GET', path: '/api/todos');
      expect(calls, 1);

      // Wait past TTL — next validate should re-fetch
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await v.validate(method: 'GET', path: '/api/todos');
      expect(calls, 2);
    });
  });
}
