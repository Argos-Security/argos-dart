import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A single validation violation reported by [SpecValidator].
class SdkValidationViolation {
  final String type;
  final String? field;
  final String message;
  final int severity;

  const SdkValidationViolation({
    required this.type,
    this.field,
    required this.message,
    required this.severity,
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        if (field != null) 'field': field,
        'message': message,
        'severity': severity,
      };
}

/// Structured result of a single `validate` call.
class SdkValidationResult {
  final bool valid;
  final bool routeMatched;
  final String? matchedPath;
  final List<SdkValidationViolation> violations;

  const SdkValidationResult({
    required this.valid,
    required this.routeMatched,
    this.matchedPath,
    this.violations = const [],
  });

  Map<String, dynamic> toJson() => {
        'valid': valid,
        'route_matched': routeMatched,
        if (matchedPath != null) 'matched_path': matchedPath,
        'violations': violations.map((v) => v.toJson()).toList(),
      };
}

/// Fetches the Argos OpenAPI spec on demand, caches it for an hour, and
/// validates outbound request payloads locally before they are sent to
/// `/api/v1/ingest`. Mirrors the Go reference SDK implementation.
///
/// Designed to fail open: any error during fetch/parse/validate yields a
/// permissive result and is logged rather than thrown.
class SpecValidator {
  final String baseUrl;
  final String apiKey;
  final http.Client _http;
  final Duration ttl;

  Map<String, dynamic>? _spec;
  DateTime? _lastFetch;
  List<_CompiledPath>? _paths;

  SpecValidator(
    this.baseUrl,
    this.apiKey, {
    http.Client? httpClient,
    this.ttl = const Duration(hours: 1),
  }) : _http = httpClient ?? http.Client();

  bool get isLoaded => _spec != null;
  DateTime? get lastFetch => _lastFetch;
  int get pathCount => _paths?.length ?? 0;

  /// Eagerly fetch the spec. Safe to call from a background isolate/Future.
  /// Errors are swallowed — call [validate] to drive lazy reload.
  Future<void> initialize() async {
    try {
      await _fetchAndLoad();
    } catch (e) {
      _log('Spec validator will retry/initialize on demand: $e');
    }
  }

  Future<void> _fetchAndLoad() async {
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}/api/v1/spec');
    final res = await _http.get(uri, headers: {
      'X-API-Key': apiKey,
      'Content-Type': 'application/json',
    }).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception('failed to fetch spec: status ${res.statusCode}');
    }

    final envelope = jsonDecode(res.body) as Map<String, dynamic>;
    final raw = envelope['spec'];
    if (raw == null) throw Exception('fetched empty openapi spec');

    final Map<String, dynamic> parsed = raw is String
        ? jsonDecode(raw) as Map<String, dynamic>
        : raw as Map<String, dynamic>;

    final paths = (parsed['paths'] as Map?)?.cast<String, dynamic>() ?? const {};
    _paths = paths.entries
        .map((e) => _CompiledPath(e.key, e.value as Map<String, dynamic>))
        .toList();
    _spec = parsed;
    _lastFetch = DateTime.now();
    _log('OpenAPI spec loaded (${_paths!.length} paths)');
  }

  Future<void> _ensureFresh() async {
    final stale = _spec == null ||
        _lastFetch == null ||
        DateTime.now().difference(_lastFetch!) > ttl;
    if (!stale) return;
    try {
      await _fetchAndLoad();
    } catch (e) {
      _log('Background spec refresh failed: $e');
      // Defer next attempt by 5 minutes
      _lastFetch = DateTime.now().subtract(ttl - const Duration(minutes: 5));
    }
  }

  /// Validate a single outbound request against the cached spec.
  ///
  /// Returns `null` if no spec is available (after refresh attempt) — callers
  /// should treat this as "validation skipped".
  Future<SdkValidationResult?> validate({
    required String method,
    required String path,
    Map<String, String> headers = const {},
    Map<String, String> query = const {},
    String? body,
  }) async {
    await _ensureFresh();
    if (_paths == null) return null;

    final normalizedMethod = method.toLowerCase();

    _CompiledPath? matched;
    for (final p in _paths!) {
      if (p.regex.hasMatch(path)) {
        matched = p;
        break;
      }
    }

    if (matched == null) {
      return SdkValidationResult(
        valid: false,
        routeMatched: false,
        violations: const [
          SdkValidationViolation(
            type: 'UNKNOWN_ROUTE',
            message: 'No route matched in spec',
            severity: 80,
          ),
        ],
      );
    }

    final operation = matched.operations[normalizedMethod];
    if (operation == null) {
      return SdkValidationResult(
        valid: false,
        routeMatched: true,
        matchedPath: matched.template,
        violations: [
          SdkValidationViolation(
            type: 'UNKNOWN_ROUTE',
            message: 'Method ${method.toUpperCase()} not allowed for ${matched.template}',
            severity: 80,
          ),
        ],
      );
    }

    final violations = <SdkValidationViolation>[];

    // Well-formed-JSON check when the operation declares a JSON body.
    final requestBody = operation['requestBody'] as Map<String, dynamic>?;
    final hasJsonBody = requestBody != null &&
        ((requestBody['content'] as Map?)?.containsKey('application/json') ?? false);

    if (hasJsonBody && body != null && body.isNotEmpty) {
      try {
        jsonDecode(body);
      } catch (e) {
        violations.add(SdkValidationViolation(
          type: 'INVALID_BODY',
          message: 'Body is not valid JSON: $e',
          severity: 50,
        ));
      }
    }

    return SdkValidationResult(
      valid: violations.isEmpty,
      routeMatched: true,
      matchedPath: matched.template,
      violations: violations,
    );
  }

  void close() => _http.close();

  void _log(String msg) {
    // ignore: avoid_print
    print('[Argos-SDK] $msg');
  }
}

class _CompiledPath {
  final String template;
  final RegExp regex;
  final Map<String, dynamic> operations;

  _CompiledPath(this.template, Map<String, dynamic> item)
      : regex = RegExp('^${template.replaceAllMapped(RegExp(r'\{([^}]+)\}'), (_) => '([^/]+)')}\$'),
        operations = item;
}
