import 'dart:convert';

import '../../domain/errors/errors.dart';
import '../../ports/outbound/transport_response.dart';

/// Translates raw [TransportResponse] into a parsed JSON map, or throws
/// the right [ArgosError] subtype. Centralizes wire-format quirks
/// (verdict-bearing 403 on /ingest, retry-after, …) in one place.
class ResponseInterpreter {
  /// Interpret a response from an ingest-style endpoint. A 403 here is the
  /// ML engine's BLOCK verdict — surface it as a parsed JSON map with
  /// `signal=BLOCK` so the caller treats it like a normal verdict response.
  static Map<String, dynamic> interpretIngest(TransportResponse res) {
    if (res.isSuccess) return _parse(res.body);

    if (res.statusCode == 401) {
      throw ArgosAuthenticationError('Invalid API key', 401, res.body);
    }
    if (res.statusCode == 403) {
      final parsed = _parse(res.body);
      parsed.putIfAbsent('signal', () => 'BLOCK');
      return parsed;
    }
    if (res.statusCode == 429) {
      throw ArgosRateLimitError(
        'Rate limit exceeded', 429, res.body, res.retryAfter);
    }
    if (res.statusCode >= 500) {
      throw ArgosServerError(
        'Server error ${res.statusCode}', res.statusCode, res.body);
    }
    throw ArgosHttpError('HTTP ${res.statusCode}', res.statusCode, res.body);
  }

  /// Interpret a response from a non-ingest endpoint. 403 here means
  /// "access denied" (not a verdict) — throw.
  static Map<String, dynamic> interpret(TransportResponse res) {
    if (res.isSuccess) return _parse(res.body);

    if (res.statusCode == 401) {
      throw ArgosAuthenticationError('Invalid API key', 401, res.body);
    }
    if (res.statusCode == 403) {
      throw ArgosAuthenticationError('Access denied', 403, res.body);
    }
    if (res.statusCode == 429) {
      throw ArgosRateLimitError(
        'Rate limit exceeded', 429, res.body, res.retryAfter);
    }
    if (res.statusCode >= 500) {
      throw ArgosServerError(
        'Server error ${res.statusCode}', res.statusCode, res.body);
    }
    throw ArgosHttpError('HTTP ${res.statusCode}', res.statusCode, res.body);
  }

  static Map<String, dynamic> _parse(String body) {
    if (body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return decoded.cast<String, dynamic>();
    return <String, dynamic>{};
  }
}
