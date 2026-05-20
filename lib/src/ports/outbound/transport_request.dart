/// Request envelope handed to [ArgosTransport]. Carries everything the
/// transport needs to issue an HTTP call — I/O-agnostic.
class TransportRequest {
  final String method;
  final String endpoint;
  final Object? body;
  final Map<String, String>? extraHeaders;

  const TransportRequest(
    this.method,
    this.endpoint, {
    this.body,
    this.extraHeaders,
  });
}
