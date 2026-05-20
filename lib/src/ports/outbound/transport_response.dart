/// Raw transport response — bytes + status only. The application layer
/// is responsible for deserializing into typed models.
class TransportResponse {
  final int statusCode;
  final String body;
  final Duration? retryAfter;

  const TransportResponse(this.statusCode, this.body, {this.retryAfter});

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}
