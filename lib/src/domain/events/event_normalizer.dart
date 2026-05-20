/// Pure transformation: takes a raw event payload + caller-supplied
/// metadata and returns a metadata map with every backend-required key
/// filled in (env_id, client_ip, externalID, …).
class EventNormalizer {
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
          (payload['actor'] as Map?)?['ip'];
    }

    if (!m.containsKey('externalID') && !m.containsKey('external_id')) {
      m['externalID'] = payload['user_id'] ??
          (payload['actor'] as Map?)?['user_id'] ??
          'anonymous';
    }

    return m;
  }
}
