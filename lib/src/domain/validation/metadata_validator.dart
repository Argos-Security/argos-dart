import '../errors/errors.dart';

final _uuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

final _ipv4Regex = RegExp(
  r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$',
);

final _rfc3339Regex = RegExp(
  r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$',
);

/// Validates outbound metadata before it's sent to `/api/v1/ingest`.
/// Throws [ArgosValidationError] on any failure.
void validateMetadata(Map<String, dynamic> metadata) {
  final errors = <String>[];

  final extId = metadata['externalID'] ?? metadata['external_id'];
  if (extId == null || extId.toString().isEmpty) {
    errors.add('externalID: cannot be empty');
  } else if (extId.toString().length > 512) {
    errors.add('externalID: exceeds 512 characters');
  }

  final envId = metadata['env_id'];
  if (envId != null && envId.toString().isNotEmpty) {
    if (!_uuidRegex.hasMatch(envId.toString())) {
      errors.add('env_id: must be a valid UUID');
    }
  }

  final ip = metadata['client_ip'];
  if (ip != null && ip.toString().isNotEmpty) {
    if (!_isValidIp(ip.toString())) {
      errors.add('client_ip: must be a valid IP address');
    }
  }

  final ts = metadata['timestamp'];
  if (ts != null && ts.toString().isNotEmpty) {
    if (!_rfc3339Regex.hasMatch(ts.toString())) {
      errors.add('timestamp: must be RFC3339 format');
    }
  }

  final ua = metadata['userAgent'];
  if (ua != null && ua.toString().length > 1024) {
    errors.add('userAgent: exceeds 1024 characters');
  }

  final sid = metadata['sessionID'];
  if (sid != null && sid.toString().length > 256) {
    errors.add('sessionID: exceeds 256 characters');
  }

  if (errors.isNotEmpty) {
    throw ArgosValidationError('Metadata validation failed: $errors');
  }
}

bool _isValidIp(String ip) {
  final m = _ipv4Regex.firstMatch(ip);
  if (m != null) {
    for (var i = 1; i <= 4; i++) {
      final octet = int.tryParse(m.group(i) ?? '');
      if (octet == null || octet > 255) return false;
    }
    return true;
  }
  return ip.contains(':');
}
