import '../errors/errors.dart';

/// Pure transformation from caller-supplied input to the strict v2 event
/// shape parsed by `services/ingestion/internal/domain/event.go`.
///
/// The parser requires `event.type`, `event.method`, `event.path` and
/// `actor.ip`. Callers may either pass that shape directly, or an ergonomic
/// flat event (`{"event_type": "login", "user_id": "u1", ...}`) which is
/// normalised here. A flat event without any event type is rejected locally
/// with a message naming the missing field.
class EventNormalizer {
  static const _consumedFlatKeys = <String>{
    'event_type',
    'eventType',
    'type',
    'method',
    'http_method',
    'path',
    'url',
    'timestamp',
    'ip',
    'client_ip',
    'ip_address',
    'user_id',
    'userId',
    'user',
    'user_agent',
    'userAgent',
    'ua',
    'session_id',
    'sessionId',
    'body',
    'data',
  };

  /// Normalises metadata (env id / client ip / externalID). Unchanged
  /// behaviour from 1.0.0.
  static Map<String, dynamic> normalize(
    Map<String, dynamic> payload,
    Map<String, dynamic>? metadata, {
    String? environmentId,
  }) {
    final m = Map<String, dynamic>.from(metadata ?? const <String, dynamic>{});

    if (!m.containsKey('env_id') && environmentId != null) {
      m['env_id'] = environmentId;
    }

    if (!m.containsKey('client_ip')) {
      m['client_ip'] = m['ipAddress'] ??
          payload['ip_address'] ??
          payload['client_ip'] ??
          payload['ip'] ??
          (payload['actor'] as Map?)?['ip'];
    }

    if (!m.containsKey('externalID') && !m.containsKey('external_id')) {
      m['externalID'] = payload['user_id'] ??
          (payload['actor'] as Map?)?['user_id'] ??
          'anonymous';
    }

    return m;
  }

  /// Returns the strict v2 payload (`schema_version`, `event`, `actor`,
  /// `data`, `performance`).
  ///
  /// Throws [ArgosValidationError] naming the missing required field when the
  /// input cannot be normalised.
  static Map<String, dynamic> normalizePayload(
    Map<String, dynamic> payload, {
    Map<String, dynamic>? metadata,
  }) {
    final eventRaw = payload['event'];
    if (eventRaw is Map) {
      return _fromStructured(
        payload,
        Map<String, dynamic>.from(eventRaw),
        metadata,
      );
    }
    return _fromFlat(payload, metadata);
  }

  static Map<String, dynamic> _fromStructured(
    Map<String, dynamic> payload,
    Map<String, dynamic> event,
    Map<String, dynamic>? metadata,
  ) {
    final type = _required(event, 'type', 'event.type');
    final method = _required(event, 'method', 'event.method');
    final path = _required(event, 'path', 'event.path');
    event['type'] = type;
    event['method'] = method;
    event['path'] = path;
    event.putIfAbsent(
      'timestamp',
      () => DateTime.now().toUtc().toIso8601String(),
    );

    final actor = payload['actor'] is Map
        ? Map<String, dynamic>.from(payload['actor'] as Map)
        : <String, dynamic>{};
    final ip = _firstNonEmpty([
      actor['ip'],
      payload['ip'],
      payload['client_ip'],
      metadata?['client_ip'],
    ]);
    if (ip == null) {
      throw const ArgosValidationError('missing required field: actor.ip');
    }
    actor['ip'] = ip;

    final data = payload['data'] is Map
        ? Map<String, dynamic>.from(payload['data'] as Map)
        : <String, dynamic>{};
    final performance = payload['performance'] is Map
        ? Map<String, dynamic>.from(payload['performance'] as Map)
        : <String, dynamic>{};

    return {
      'schema_version': payload['schema_version'] ?? 2,
      'event': event,
      'actor': actor,
      'data': data,
      'performance': performance,
    };
  }

  static Map<String, dynamic> _fromFlat(
    Map<String, dynamic> payload,
    Map<String, dynamic>? metadata,
  ) {
    final rawType = _firstNonEmpty([
      payload['event_type'],
      payload['eventType'],
      payload['type'],
    ]);
    if (rawType == null) {
      throw const ArgosValidationError(
        'missing required field: event.type '
        '(supply event_type, or send a structured payload with event.type)',
      );
    }

    final method = _firstNonEmpty([payload['method'], payload['http_method']]) ??
        'POST';
    final path = _firstNonEmpty([payload['path'], payload['url']]) ?? '/';
    final ip = _firstNonEmpty([
          payload['ip'],
          payload['client_ip'],
          payload['ip_address'],
          metadata?['client_ip'],
        ]) ??
        '0.0.0.0';
    final userId = _firstNonEmpty([
          payload['user_id'],
          payload['userId'],
          payload['user'],
        ]) ??
        'anonymous';
    final ua = _firstNonEmpty([
          payload['user_agent'],
          payload['userAgent'],
          payload['ua'],
        ]) ??
        '';
    final sessionId = _firstNonEmpty([
      payload['session_id'],
      payload['sessionId'],
    ]);

    final data = payload['data'] is Map
        ? Map<String, dynamic>.from(payload['data'] as Map)
        : <String, dynamic>{};
    if (payload['body'] is String) {
      data['body'] = payload['body'];
    }
    final extras = <String, dynamic>{
      for (final entry in payload.entries)
        if (!_consumedFlatKeys.contains(entry.key) &&
            entry.key != 'schema_version')
          entry.key: entry.value,
    };
    if (extras.isNotEmpty) data['fields'] = extras;

    return {
      'schema_version': payload['schema_version'] ?? 2,
      'event': {
        'type': rawType,
        'method': method,
        'path': path,
        'timestamp': _firstNonEmpty([payload['timestamp']]) ??
            DateTime.now().toUtc().toIso8601String(),
      },
      'actor': {
        'ip': ip,
        'user_id': userId,
        'ua': ua,
        if (sessionId != null) 'session_id': sessionId,
      },
      'data': data,
      'performance': <String, dynamic>{},
    };
  }

  static String _required(
    Map<String, dynamic> map,
    String key,
    String label,
  ) {
    final v = map[key];
    if (v == null || v.toString().trim().isEmpty) {
      throw ArgosValidationError('missing required field: $label');
    }
    return v.toString();
  }

  static String? _firstNonEmpty(List<Object?> values) {
    for (final v in values) {
      if (v != null && v.toString().trim().isNotEmpty) return v.toString();
    }
    return null;
  }
}
