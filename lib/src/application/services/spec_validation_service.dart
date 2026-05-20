import 'dart:async';

import '../../domain/validation/openapi_spec.dart';
import '../../domain/validation/openapi_validator.dart';
import '../../domain/validation/spec_validation_result.dart';
import '../../ports/outbound/clock.dart';
import '../../ports/outbound/diagnostics.dart';
import '../../ports/outbound/spec_source.dart';

/// Application-level service: owns the cached [OpenApiSpec] (refreshed via
/// [SpecSource] with the configured TTL) and delegates pure validation to
/// [OpenApiValidator].
///
/// Fails open — fetch/parse errors yield a `null` validation result that
/// callers treat as "skipped".
class SpecValidationService {
  final SpecSource _source;
  final Clock _clock;
  final Diagnostics _diag;
  final Duration ttl;

  OpenApiSpec? _spec;
  DateTime? _lastFetch;

  SpecValidationService({
    required SpecSource source,
    Clock? clock,
    Diagnostics? diagnostics,
    this.ttl = const Duration(hours: 1),
  })  : _source = source,
        _clock = clock ?? const SystemClock(),
        _diag = diagnostics ?? const StdoutDiagnostics();

  bool      get isLoaded  => _spec != null;
  DateTime? get lastFetch => _lastFetch;
  int       get pathCount => _spec?.paths.length ?? 0;

  /// Eagerly fetch the spec. Swallows errors.
  Future<void> initialize() async {
    try {
      await _fetchAndLoad();
    } catch (e) {
      _diag.warn('Spec validator will retry/initialize on demand: $e');
    }
  }

  Future<SdkValidationResult?> validate({
    required String method,
    required String path,
    Map<String, String> headers = const {},
    Map<String, String> query   = const {},
    String? body,
  }) async {
    await _ensureFresh();
    final spec = _spec;
    if (spec == null) return null;
    return OpenApiValidator.validate(
      spec,
      method,
      path,
      headers: headers,
      query: query,
      body: body,
    );
  }

  Future<void> _ensureFresh() async {
    final stale = _spec == null ||
        _lastFetch == null ||
        _clock.now().difference(_lastFetch!) > ttl;
    if (!stale) return;
    try {
      await _fetchAndLoad();
    } catch (e) {
      _diag.warn('Background spec refresh failed: $e');
      // Push lastFetch forward so we don't hammer the gateway after failure.
      _lastFetch = _clock.now().subtract(ttl - const Duration(minutes: 5));
    }
  }

  Future<void> _fetchAndLoad() async {
    final raw = await _source.fetch();
    final parsed = OpenApiSpec.parse(raw);
    if (parsed == null) throw Exception('fetched empty openapi spec');

    _spec = parsed;
    _lastFetch = _clock.now();
    _diag.info('OpenAPI spec loaded (${parsed.paths.length} paths)');
  }
}
