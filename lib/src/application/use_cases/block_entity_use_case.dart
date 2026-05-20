import '../../domain/models/blocklist_entry.dart';
import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/transport_request.dart';
import '../services/response_interpreter.dart';

class BlockEntityUseCase {
  final ArgosTransport _transport;

  BlockEntityUseCase({required ArgosTransport transport}) : _transport = transport;

  Future<void> blockIp(String ip, String envId, [String? reason]) async {
    final res = await _transport.send(TransportRequest(
      'POST',
      '/api/v1/admin/blocklist',
      body: {
        'type': 'ip',
        'value': ip,
        'environment_id': envId,
        'reason': reason ?? 'blocked by Argos SDK',
      },
    ));
    ResponseInterpreter.interpret(res);
  }

  Future<void> blockUser(String userId, String envId, [String? reason]) async {
    final res = await _transport.send(TransportRequest(
      'POST',
      '/api/v1/admin/blocklist',
      body: {
        'type': 'user',
        'value': userId,
        'environment_id': envId,
        'reason': reason ?? 'blocked by Argos SDK',
      },
    ));
    ResponseInterpreter.interpret(res);
  }

  Future<void> unblock(String entryId) async {
    final res = await _transport.send(TransportRequest(
      'DELETE',
      '/api/v1/admin/blocklist/${Uri.encodeComponent(entryId)}',
    ));
    ResponseInterpreter.interpret(res);
  }

  Future<List<BlocklistEntry>> list() async {
    try {
      final res = await _transport.send(
        const TransportRequest('GET', '/api/v1/admin/blocklist'),
      );
      final parsed = ResponseInterpreter.interpret(res);
      final items = parsed['items'] ?? parsed['entries'] ?? parsed['blocklist'];
      if (items is List) {
        return items
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => BlocklistEntry.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }
}
