import 'dart:async';

typedef _QueueEntry = ({Map<String, dynamic> payload, Map<String, dynamic>? metadata});

class EventQueue {
  final dynamic _client; // ArgosClient — avoid circular import
  final int maxSize;
  final Duration flushInterval;

  final List<_QueueEntry> _queue = [];
  Timer? _timer;

  EventQueue(this._client, {required this.maxSize, required this.flushInterval});

  void start() {
    _timer = Timer.periodic(flushInterval, (_) => flush());
  }

  void enqueue(Map<String, dynamic> payload, Map<String, dynamic>? metadata) {
    if (_queue.length >= maxSize) _queue.removeAt(0);
    _queue.add((payload: payload, metadata: metadata));
  }

  Future<void> flush() async {
    if (_queue.isEmpty) return;
    final events = List<_QueueEntry>.of(_queue);
    _queue.clear();
    try {
      if (events.length == 1) {
        await _client.ingest(events.first.payload, events.first.metadata);
      } else {
        await _client.ingestBatch(
          events.map((e) => e.payload).toList(),
          events.map((e) => e.metadata).toList(),
        );
      }
    } catch (_) {}
  }

  void stop() {
    _timer?.cancel();
    // Fire-and-forget final flush
    flush();
  }
}
