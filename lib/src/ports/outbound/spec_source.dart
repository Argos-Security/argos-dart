/// Outbound port: where the SDK obtains the OpenAPI document.
/// Default adapter fetches it from `GET /api/v1/spec` via [ArgosTransport];
/// tests can pass a static string.
abstract class SpecSource {
  /// Fetch the raw OpenAPI document. Implementations should return `null`
  /// (rather than throw) when the document is unavailable — callers will
  /// treat the validator as inactive.
  Future<String?> fetch();
}
