import '../../domain/configuration/argos_config.dart';
import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/transport_request.dart';
import '../services/response_interpreter.dart';

/// Best-effort env_id detection via `GET /api/v1/me`. Mirrors the Go
/// reference SDK behaviour — host apps should not need to call this
/// manually because [ArgosClient] fires it at construction.
class DetectEnvironmentUseCase {
  final ArgosTransport _transport;
  final ArgosConfig _config;

  DetectEnvironmentUseCase({
    required ArgosTransport transport,
    required ArgosConfig config,
  })  : _transport = transport,
        _config = config;

  Future<void> execute() async {
    if (_config.environmentId != null) return;
    try {
      final res = await _transport.send(
        const TransportRequest('GET', '/api/v1/me'),
      );
      if (!res.isSuccess) return;
      final parsed = ResponseInterpreter.interpret(res);
      final id = parsed['environment_id'];
      if (id is String && id.isNotEmpty) _config.environmentId = id;
    } catch (_) {
      // best effort
    }
  }
}
