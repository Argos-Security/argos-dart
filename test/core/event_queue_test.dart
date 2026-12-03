import 'package:test/test.dart';

import 'package:argos_sdk/argos_sdk.dart';
import 'package:argos_sdk/src/application/use_cases/event_queue_use_case.dart';
import 'package:argos_sdk/src/application/use_cases/ingest_batch_use_case.dart';
import 'package:argos_sdk/src/application/use_cases/ingest_event_use_case.dart';
import 'package:argos_sdk/src/domain/caching/blocklist_cache.dart';
import 'package:argos_sdk/src/application/use_cases/block_entity_use_case.dart';

/// In-memory transport that records every TransportRequest body so the
/// test can assert what reached the wire (without booting a real server).
class _MemoryTransport implements ArgosTransport {
  final List<TransportRequest> sent = [];
  @override
  Future<TransportResponse> send(TransportRequest req) async {
    sent.add(req);
    if (req.endpoint.contains('/ingest/batch')) {
      return TransportResponse(200, '{"event_ids":["a","b","c"]}');
    }
    return TransportResponse(200, '{"event_id":"id","signal":"ALLOW"}');
  }
  @override
  void close() {}
}

class _StaticSpecSource implements SpecSource {
  @override
  Future<String?> fetch() async => null;
}

Map<String, dynamic> _event() => {
      'event': {'type': 'login', 'method': 'POST', 'path': '/login'},
      'actor': {'ip': '203.0.113.5', 'user_id': 'u1'},
      'data': <String, dynamic>{},
    };

void main() {
  group('EventQueueUseCase', () {
    EventQueueUseCase makeQueue(_MemoryTransport t, {int maxSize = 10}) {
      final config = ArgosConfig(apiKey: 'k');
      final diag = const StdoutDiagnostics();
      final spec = SpecValidationService(source: _StaticSpecSource(), diagnostics: diag);
      final cache = BlocklistCache(ttl: const Duration(minutes: 1));
      final block = BlockEntityUseCase(transport: t);
      final ingest = IngestEventUseCase(
        config: config,
        transport: t,
        spec: spec,
        cache: cache,
        block: block,
        diagnostics: diag,
      );
      final batch = IngestBatchUseCase(config: config, transport: t);
      return EventQueueUseCase(
        maxSize: maxSize,
        flushInterval: const Duration(hours: 1),
        ingest: ingest,
        batch: batch,
      );
    }

    test('enqueues without flushing', () {
      final t = _MemoryTransport();
      final q = makeQueue(t);
      q.enqueue(_event(), null);
      q.enqueue(_event(), null);
      expect(t.sent, isEmpty);
      q.stop();
    });

    test('drops oldest when maxSize exceeded then flushes the rest', () async {
      final t = _MemoryTransport();
      final q = makeQueue(t, maxSize: 2);
      q.enqueue(_event(), null);
      q.enqueue(_event(), null);
      q.enqueue(_event(), null); // drops the first
      await q.flush();
      final batchReq = t.sent.firstWhere((r) => r.endpoint.contains('/ingest/batch'));
      final events = (batchReq.body as Map)['events'] as List;
      expect(events.length, 2);
    });

    test('single event uses /ingest', () async {
      final t = _MemoryTransport();
      final q = makeQueue(t);
      q.enqueue(_event(), null);
      await q.flush();
      expect(t.sent.any((r) => r.endpoint == '/api/v1/ingest'), isTrue);
    });

    test('multiple events use /ingest/batch', () async {
      final t = _MemoryTransport();
      final q = makeQueue(t);
      q.enqueue(_event(), null);
      q.enqueue(_event(), null);
      await q.flush();
      expect(t.sent.any((r) => r.endpoint == '/api/v1/ingest/batch'), isTrue);
    });

    test('empty flush is a no-op', () async {
      final t = _MemoryTransport();
      final q = makeQueue(t);
      await q.flush();
      expect(t.sent, isEmpty);
    });
  });
}
