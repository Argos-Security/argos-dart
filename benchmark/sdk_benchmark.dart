// Measured micro-benchmarks for the claims in README.md and docs/limits.md.
//
// Run with:
//   dart run benchmark/sdk_benchmark.dart
//
// Everything is in-process: the transport is an in-memory stub, so the numbers
// isolate SDK overhead (cache, packet building, middleware) rather than network
// latency. See docs/benchmarks.md for the recorded run and methodology.

import 'dart:convert';
import 'dart:io';

import 'package:argos_sdk/argos_sdk.dart';
import 'package:argos_sdk/src/domain/caching/blocklist_cache.dart';
import 'package:argos_sdk/src/domain/resilience/circuit_breaker.dart';
import 'package:shelf/shelf.dart';

const _iterations = 100000;

class _StubTransport implements ArgosTransport {
  int ingestCalls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    final endpoint = request.endpoint;
    if (endpoint.contains('/ingest')) {
      ingestCalls++;
      return const TransportResponse(200, '{"signal":"ALLOW"}');
    }
    if (endpoint.contains('/admin/blocklist')) {
      return const TransportResponse(200, '{"blocked":false}');
    }
    if (endpoint.contains('/me')) {
      return const TransportResponse(200, '{"environment_id":"00000000-0000-0000-0000-000000000000"}');
    }
    return const TransportResponse(200, '{}');
  }

  @override
  void close() {}
}

class _StaticSpecSource implements SpecSource {
  @override
  Future<String?> fetch() async => jsonEncode({
        'openapi': '3.0.0',
        'paths': {
          '/api/test': {
            'get': {
              'responses': {
                '200': {'description': 'ok'}
              }
            }
          }
        }
      });
}

ArgosClient _client(_StubTransport transport) => ArgosClient.withPorts(
      config: ArgosConfig(
        apiKey: 'bench',
        baseUrl: 'http://localhost',
        environmentId: '00000000-0000-0000-0000-000000000000',
        maxRetries: 0,
        flushInterval: const Duration(hours: 1),
      ),
      transport: transport,
      breaker: CircuitBreaker(threshold: 5, timeout: const Duration(seconds: 60)),
      specSource: _StaticSpecSource(),
    );

double _nsPerOp(int iterations, void Function() body) {
  final sw = Stopwatch()..start();
  for (var i = 0; i < iterations; i++) {
    body();
  }
  sw.stop();
  return sw.elapsedMicroseconds * 1000 / iterations;
}

Future<void> _time(String label, int iterations, Future<void> Function(int) body) async {
  // Warm-up.
  for (var i = 0; i < 1000; i++) {
    await body(i);
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iterations; i++) {
    await body(i);
  }
  sw.stop();
  final ns = sw.elapsedMicroseconds * 1000 / iterations;
  final ops = 1e9 / ns;
  print('${label.padRight(38)} ${ns.toStringAsFixed(1).padLeft(10)} ns/op  '
      '${ops.toStringAsFixed(0).padLeft(12)} ops/s');
}

Future<void> main() async {
  print('Argos Dart SDK — in-process micro-benchmarks');
  print('Dart ${Platform.version.split(' ').first}  |  iterations per case: $_iterations\n');

  // 1. Blocklist cache hit — the "cheap blocklist check" fast path.
  final cache = BlocklistCache(ttl: const Duration(seconds: 60));
  for (var i = 0; i < 1000; i++) {
    cache.set('ip:10.0.0.$i', true, 'bench');
  }
  final cacheNs = _nsPerOp(_iterations, () {
    cache.get('ip:10.0.0.1');
  });
  print('blocklist cache hit                    '
      '${cacheNs.toStringAsFixed(1).padLeft(10)} ns/op  '
      '${(1e9 / cacheNs).toStringAsFixed(0).padLeft(12)} ops/s');

  // 2. Packet construction — runs on every request in every middleware.
  final packetNs = _nsPerOp(_iterations ~/ 2, () {
    buildPacket(
      method: 'POST',
      path: '/api/todos',
      query: const {'page': '1'},
      userId: 'user-1',
      clientIp: '203.0.113.7',
      userAgent: 'bench/1.0',
      source: 'bench',
      environmentId: '00000000-0000-0000-0000-000000000000',
      body: '{"text":"buy milk"}',
      headers: const {'content-type': 'application/json'},
    );
  });
  print('buildPacket()                          '
      '${packetNs.toStringAsFixed(1).padLeft(10)} ns/op  '
      '${(1e9 / packetNs).toStringAsFixed(0).padLeft(12)} ops/s');

  // 3. Middleware overhead with an in-memory transport (no network).
  final transport = _StubTransport();
  final client = _client(transport);
  // Let the async spec bootstrap finish.
  await Future<void>.delayed(const Duration(milliseconds: 50));

  Future<Response> baselineHandler(Request _) async => Response.ok('ok');
  final syncMw = createShelfMiddleware(client, mode: MiddlewareMode.sync);
  final asyncMw = createShelfMiddleware(client, mode: MiddlewareMode.async_);
  Request freshRequest() => Request('GET', Uri.parse('http://localhost/api/test'));

  await _time('bare handler (baseline)', _iterations ~/ 10,
      (_) async { await baselineHandler(freshRequest()); });
  await _time('middleware sync, ALLOW', _iterations ~/ 10,
      (_) async { await syncMw(baselineHandler)(freshRequest()); });
  await _time('middleware async_ (enqueue)', _iterations ~/ 10,
      (_) async { await asyncMw(baselineHandler)(freshRequest()); });

  print('\ningest calls issued by stub: ${transport.ingestCalls}');
  print('Note: numbers exclude real network/API latency; see docs/benchmarks.md.');
  client.close();
}
