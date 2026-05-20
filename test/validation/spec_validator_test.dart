import 'dart:convert';

import 'package:test/test.dart';

import 'package:argos_sdk/argos_sdk.dart';

const _miniSpec = {
  'openapi': '3.0.0',
  'paths': {
    '/api/todos': {
      'get': {'summary': 'list'},
      'post': {
        'summary': 'create',
        'requestBody': {
          'content': {
            'application/json': <String, dynamic>{'schema': <String, dynamic>{}},
          },
        },
      },
    },
    '/api/todos/{id}': {
      'patch': {'summary': 'update'},
      'delete': {'summary': 'destroy'},
    },
  },
};

class _StubSpecSource implements SpecSource {
  int callCount = 0;
  String? Function() responder;
  _StubSpecSource(this.responder);
  @override
  Future<String?> fetch() async {
    callCount++;
    return responder();
  }
}

class _StubClock implements Clock {
  DateTime _now = DateTime.utc(2026, 1, 1);
  @override
  DateTime now() => _now;
  void advance(Duration d) => _now = _now.add(d);
}

class _NullDiagnostics implements Diagnostics {
  @override void info (String m) {}
  @override void warn (String m) {}
  @override void error(String m) {}
}

({SpecValidationService svc, _StubSpecSource src, _StubClock clock}) _make({
  bool returnSpec = true,
  Duration ttl = const Duration(hours: 1),
}) {
  final src = _StubSpecSource(() => returnSpec ? jsonEncode(_miniSpec) : null);
  final clock = _StubClock();
  final svc = SpecValidationService(
    source: src,
    clock: clock,
    diagnostics: _NullDiagnostics(),
    ttl: ttl,
  );
  return (svc: svc, src: src, clock: clock);
}

void main() {
  group('SpecValidationService', () {
    test('initialize fetches and caches the spec', () async {
      final m = _make();
      await m.svc.initialize();
      expect(m.svc.isLoaded, isTrue);
      expect(m.svc.pathCount, 2);
    });

    test('initialize swallows fetch errors (fail-open)', () async {
      final m = _make(returnSpec: false);
      await m.svc.initialize();
      expect(m.svc.isLoaded, isFalse);
    });

    test('validate returns null when spec is not loaded and fetch fails', () async {
      final m = _make(returnSpec: false);
      final r = await m.svc.validate(method: 'GET', path: '/api/todos');
      expect(r, isNull);
    });

    test('happy path: known route returns valid=true', () async {
      final m = _make();
      await m.svc.initialize();
      final r = await m.svc.validate(method: 'GET', path: '/api/todos');
      expect(r!.valid, isTrue);
      expect(r.routeMatched, isTrue);
      expect(r.matchedPath, '/api/todos');
      expect(r.violations, isEmpty);
    });

    test('path with parameter matches /api/todos/{id}', () async {
      final m = _make();
      await m.svc.initialize();
      final r = await m.svc.validate(method: 'PATCH', path: '/api/todos/42');
      expect(r!.valid, isTrue);
      expect(r.matchedPath, '/api/todos/{id}');
    });

    test('unknown route reports UNKNOWN_ROUTE with severity 80', () async {
      final m = _make();
      await m.svc.initialize();
      final r = await m.svc.validate(method: 'GET', path: '/no/such/route');
      expect(r!.valid, isFalse);
      expect(r.routeMatched, isFalse);
      expect(r.violations, hasLength(1));
      expect(r.violations.first.type, 'UNKNOWN_ROUTE');
      expect(r.violations.first.severity, 80);
    });

    test('method not allowed for known path reports UNKNOWN_ROUTE', () async {
      final m = _make();
      await m.svc.initialize();
      final r = await m.svc.validate(method: 'PUT', path: '/api/todos');
      expect(r!.valid, isFalse);
      expect(r.routeMatched, isTrue);
      expect(r.violations.first.type, 'UNKNOWN_ROUTE');
      expect(r.violations.first.message, contains('PUT'));
    });

    test('malformed JSON body reports INVALID_BODY with severity 50', () async {
      final m = _make();
      await m.svc.initialize();
      final r = await m.svc.validate(
        method: 'POST',
        path: '/api/todos',
        body: 'this is not json',
      );
      expect(r!.valid, isFalse);
      expect(r.violations.first.type, 'INVALID_BODY');
      expect(r.violations.first.severity, 50);
    });

    test('cache refreshes after TTL elapses', () async {
      final m = _make(ttl: const Duration(minutes: 30));
      await m.svc.initialize();
      expect(m.src.callCount, 1);

      await m.svc.validate(method: 'GET', path: '/api/todos');
      expect(m.src.callCount, 1); // still cached

      m.clock.advance(const Duration(hours: 1)); // jump past TTL
      await m.svc.validate(method: 'GET', path: '/api/todos');
      expect(m.src.callCount, 2); // refreshed
    });
  });
}
