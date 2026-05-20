import 'dart:convert';

/// Constructs the `{payload, metadata}` packet that every framework
/// middleware ships to `/api/v1/ingest`. Pure — does not call HTTP.
Map<String, dynamic> buildPacket({
  required String method,
  required String path,
  required Map<String, String> query,
  required String userId,
  required String clientIp,
  required String userAgent,
  required String source,
  String? environmentId,
  String? body,
  Map<String, String> headers = const {},
}) {
  final isAjax = headers['X-Requested-With'] == 'XMLHttpRequest' ||
      (headers['Accept'] ?? '').contains('application/json');
  final contentLength = int.tryParse(headers['Content-Length'] ?? '0') ?? 0;

  final event = <String, dynamic>{
    'type': 'http_request',
    'method': method.toUpperCase(),
    'path': path,
    'timestamp': DateTime.now().toUtc().toIso8601String(),
  };

  final actor = <String, dynamic>{
    'user_id': userId,
    'ip': clientIp,
    'ua': userAgent,
  };

  final data = <String, dynamic>{
    'headers': headers,
    'query': query,
    'content_length': contentLength,
    'is_ajax': isAjax,
  };

  if (body != null && body.isNotEmpty) {
    data['body'] = body;
    if ((headers['Content-Type'] ?? '').contains('application/json')) {
      try {
        data['json'] = jsonDecode(body);
      } catch (_) {}
    }
  }

  final metadata = <String, dynamic>{
    'source': source,
    'client_ip': clientIp,
    'schema_version': '2',
    'userAgent': userAgent,
  };
  if (environmentId != null) metadata['env_id'] = environmentId;

  return {
    'payload': {'event': event, 'actor': actor, 'data': data},
    'metadata': metadata,
  };
}
