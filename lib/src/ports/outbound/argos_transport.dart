import 'transport_request.dart';
import 'transport_response.dart';

/// Outbound port: how the application layer talks to the Argos gateway.
/// The default adapter is `HttpArgosTransport` (package:http); tests can
/// supply an in-memory implementation.
abstract class ArgosTransport {
  Future<TransportResponse> send(TransportRequest request);
  void close();
}
