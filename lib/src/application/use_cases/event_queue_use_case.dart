import 'dart:async';

import 'ingest_batch_use_case.dart';
import 'ingest_event_use_case.dart';

typedef _Entry = ({Map<String, dynamic> payload, Map<String, dynamic>? metadata});

/// In-process event queue with periodic flushing. Owns its own timer
/// (started by [start], stopped by [stop]) and delegates the actual HTTP
/// work to [IngestEventUseCase] / [IngestBatchUseCase].
class EventQueueUseCase {
  final int maxSize;
  final Duration flushInterval;
  final IngestEventUseCase _ingest;
  final IngestBatchUseCase _batch;

  final List<_Entry> _queue = [];
  Timer? _timer;

  EventQueueUseCase({
    required this.maxSize,
    required this.flushInterval,
    required IngestEventUseCase ingest,
    required IngestBatchUseCase batch,
  })  : _ingest = ingest,
        _batch = batch;

  void start() {
    if (flushInterval > Duration.zero) {
      _timer = Timer.periodic(flushInterval, (_) => flush());
    }
  }

  void enqueue(Map<String, dynamic> payload, Map<String, dynamic>? metadata) {
    if (_queue.length >= maxSize) _queue.removeAt(0);
    _queue.add((payload: payload, metadata: metadata));
  }

  Future<void> flush() async {
    if (_queue.isEmpty) return;
    final events = List<_Entry>.of(_queue);
    _queue.clear();
    try {
      if (events.length == 1) {
        await _ingest.execute(events.first.payload, events.first.metadata);
      } else {
        await _batch.execute(
          events.map((e) => e.payload).toList(),
          events.map((e) => e.metadata).toList(),
        );
      }
    } catch (_) { /* swallow */ }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    unawaited(flush());
  }
}
