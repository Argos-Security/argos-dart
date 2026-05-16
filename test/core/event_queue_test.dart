import 'package:test/test.dart';
import 'package:argos_sdk/src/core/event_queue.dart';

class _FakeClient {
  final List<Map<String, dynamic>> ingested = [];
  final List<List<Map<String, dynamic>>> batchIngested = [];

  Future<void> ingest(Map<String, dynamic> payload, [Map<String, dynamic>? meta]) async {
    ingested.add(payload);
  }

  Future<void> ingestBatch(
    List<Map<String, dynamic>> payloads, [
    List<Map<String, dynamic>?>? metas,
  ]) async {
    batchIngested.add(payloads);
  }
}

void main() {
  group('EventQueue', () {
    test('enqueues events', () {
      final client = _FakeClient();
      final queue = EventQueue(
        client,
        maxSize: 10,
        flushInterval: const Duration(hours: 1),
      );
      queue.enqueue({'a': 1}, null);
      queue.enqueue({'b': 2}, null);
      queue.stop();
    });

    test('drops oldest when maxSize exceeded', () async {
      final client = _FakeClient();
      final queue = EventQueue(
        client,
        maxSize: 2,
        flushInterval: const Duration(hours: 1),
      );
      queue.enqueue({'id': 1}, null);
      queue.enqueue({'id': 2}, null);
      queue.enqueue({'id': 3}, null); // drops id:1
      await queue.flush();
      // Should have ingested 2 items (id:2 and id:3) as a batch
      expect(client.batchIngested.first.map((e) => e['id']).toList(), [2, 3]);
    });

    test('flushes single event via ingest', () async {
      final client = _FakeClient();
      final queue = EventQueue(
        client,
        maxSize: 10,
        flushInterval: const Duration(hours: 1),
      );
      queue.enqueue({'id': 1}, null);
      await queue.flush();
      expect(client.ingested.length, 1);
    });

    test('flushes multiple events via ingestBatch', () async {
      final client = _FakeClient();
      final queue = EventQueue(
        client,
        maxSize: 10,
        flushInterval: const Duration(hours: 1),
      );
      queue.enqueue({'id': 1}, null);
      queue.enqueue({'id': 2}, null);
      await queue.flush();
      expect(client.batchIngested.length, 1);
      expect(client.batchIngested.first.length, 2);
    });

    test('does nothing on empty flush', () async {
      final client = _FakeClient();
      final queue = EventQueue(
        client,
        maxSize: 10,
        flushInterval: const Duration(hours: 1),
      );
      await queue.flush();
      expect(client.ingested, isEmpty);
      expect(client.batchIngested, isEmpty);
    });
  });
}
