import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/transport_request.dart';

class HealthCheckUseCase {
  final ArgosTransport _transport;
  HealthCheckUseCase({required ArgosTransport transport}) : _transport = transport;

  Future<bool> execute() async {
    try {
      final res = await _transport.send(
        const TransportRequest('GET', '/health'),
      );
      return res.isSuccess;
    } catch (_) {
      return false;
    }
  }
}
