import 'dart:convert';

import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/spec_source.dart';
import '../../ports/outbound/transport_request.dart';

/// Default [SpecSource] — fetches the OpenAPI document from
/// `GET /api/v1/spec` via [ArgosTransport].
class HttpSpecSource implements SpecSource {
  final ArgosTransport _transport;
  HttpSpecSource(this._transport);

  @override
  Future<String?> fetch() async {
    final res = await _transport.send(
      const TransportRequest('GET', '/api/v1/spec'),
    );
    if (!res.isSuccess) return null;

    final envelope = jsonDecode(res.body);
    if (envelope is! Map) return null;
    final raw = envelope['spec'];
    if (raw == null) return null;
    if (raw is String) return raw;
    return jsonEncode(raw);
  }
}
