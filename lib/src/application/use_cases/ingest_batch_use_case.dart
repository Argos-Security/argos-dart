import '../../domain/configuration/argos_config.dart';
import '../../domain/events/event_normalizer.dart';
import '../../domain/models/event.dart';
import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/transport_request.dart';
import '../services/response_interpreter.dart';

class IngestBatchUseCase {
  final ArgosConfig _config;
  final ArgosTransport _transport;

  IngestBatchUseCase({
    required ArgosConfig config,
    required ArgosTransport transport,
  })  : _config = config,
        _transport = transport;

  Future<List<ArgosEvent>> execute(
    List<Map<String, dynamic>> payloads, [
    List<Map<String, dynamic>?>? metadatas,
  ]) async {
    final events = payloads.asMap().entries.map((e) {
      final m = EventNormalizer.normalize(
        e.value,
        metadatas != null && e.key < metadatas.length ? metadatas[e.key] : null,
        environmentId: _config.environmentId,
      );
      final normalized = EventNormalizer.normalizePayload(e.value, metadata: m);
      return {'payload': normalized, 'metadata': m};
    }).toList();

    final res = await _transport.send(TransportRequest(
      'POST',
      '/api/v1/ingest/batch',
      body: {'events': events},
    ));

    final parsed = ResponseInterpreter.interpret(res);
    final result = <ArgosEvent>[];
    final ids = parsed['event_ids'];
    if (ids is List) {
      for (var i = 0; i < ids.length; i++) {
        result.add(ArgosEvent.fromJson({
          'id': ids[i],
          'signal': 'ACCEPTED',
          'payload': payloads[i],
        }));
      }
    }
    return result;
  }
}
