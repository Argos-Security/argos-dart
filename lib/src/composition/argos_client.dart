import 'dart:async';

import 'package:http/http.dart' as http;

import '../adapters/http/http_argos_transport.dart';
import '../adapters/http/http_spec_source.dart';
import '../application/services/spec_validation_service.dart';
import '../application/use_cases/block_entity_use_case.dart';
import '../application/use_cases/check_access_use_case.dart';
import '../application/use_cases/detect_environment_use_case.dart';
import '../application/use_cases/event_queue_use_case.dart';
import '../application/use_cases/health_check_use_case.dart';
import '../application/use_cases/ingest_batch_use_case.dart';
import '../application/use_cases/ingest_event_use_case.dart';
import '../domain/caching/blocklist_cache.dart';
import '../domain/configuration/argos_config.dart';
import '../domain/models/block_status.dart';
import '../domain/models/blocklist_entry.dart';
import '../domain/models/event.dart';
import '../domain/resilience/circuit_breaker.dart';
import '../ports/inbound/argos_client.dart';
import '../ports/outbound/argos_transport.dart';
import '../ports/outbound/clock.dart';
import '../ports/outbound/diagnostics.dart';
import '../ports/outbound/spec_source.dart';

/// Composition root + facade. Wires every domain piece and every use case
/// behind a single, friendly surface for host apps and framework
/// middlewares.
///
/// Default constructor is fine for most consumers:
/// ```dart
/// final client = ArgosClient(ArgosConfig(apiKey: '…'));
/// ```
///
/// To inject test stubs / custom adapters, use [ArgosClient.withPorts].
class ArgosClient implements IArgosClient {
  @override
  final ArgosConfig config;

  final ArgosTransport _transport;
  final bool _ownsTransport;

  final SpecValidationService _specSvc;
  final IngestEventUseCase    _ingest;
  final IngestBatchUseCase    _ingestBatch;
  final CheckAccessUseCase    _checkAccess;
  final BlockEntityUseCase    _block;
  final DetectEnvironmentUseCase _detectEnv;
  final HealthCheckUseCase    _health;
  final EventQueueUseCase     _queue;

  ArgosClient._(_Wired w)
      : config         = w.config,
        _transport     = w.transport,
        _ownsTransport = w.ownsTransport,
        _specSvc       = w.specSvc,
        _ingest        = w.ingest,
        _ingestBatch   = w.ingestBatch,
        _checkAccess   = w.checkAccess,
        _block         = w.block,
        _detectEnv     = w.detectEnv,
        _health        = w.health,
        _queue         = w.queue {
    _queue.start();
    // Fire-and-forget bootstrap. Both calls are best-effort and never block
    // construction. Parity with the Go reference SDK.
    unawaited(_specSvc.initialize());
    unawaited(_detectEnv.execute());
  }

  factory ArgosClient(ArgosConfig config, {http.Client? httpClient}) {
    final breaker = CircuitBreaker(
      threshold: config.circuitBreakerThreshold,
      timeout: config.circuitBreakerTimeout,
    );
    final transport = HttpArgosTransport(
      config: config,
      breaker: breaker,
      httpClient: httpClient,
    );
    return ArgosClient._(_wire(
      config: config,
      transport: transport,
      breaker: breaker,
      ownsTransport: true,
    ));
  }

  factory ArgosClient.withPorts({
    required ArgosConfig config,
    required ArgosTransport transport,
    required CircuitBreaker breaker,
    SpecSource? specSource,
    Clock? clock,
    Diagnostics? diagnostics,
    bool ownsTransport = false,
  }) {
    return ArgosClient._(_wire(
      config: config,
      transport: transport,
      breaker: breaker,
      specSource: specSource,
      clock: clock,
      diagnostics: diagnostics,
      ownsTransport: ownsTransport,
    ));
  }

  static _Wired _wire({
    required ArgosConfig config,
    required ArgosTransport transport,
    required CircuitBreaker breaker,
    SpecSource? specSource,
    Clock? clock,
    Diagnostics? diagnostics,
    required bool ownsTransport,
  }) {
    final diag    = diagnostics ?? const StdoutDiagnostics();
    final source  = specSource  ?? HttpSpecSource(transport);
    final specSvc = SpecValidationService(
      source: source,
      clock: clock,
      diagnostics: diag,
      ttl: config.specCacheTtl,
    );
    final cache   = BlocklistCache(ttl: config.blocklistCacheTtl, clock: clock);
    final block   = BlockEntityUseCase(transport: transport);
    final ingest  = IngestEventUseCase(
      config: config,
      transport: transport,
      spec: specSvc,
      cache: cache,
      block: block,
      diagnostics: diag,
    );
    final batch   = IngestBatchUseCase(config: config, transport: transport);
    return _Wired(
      config: config,
      transport: transport,
      ownsTransport: ownsTransport,
      specSvc: specSvc,
      ingest: ingest,
      ingestBatch: batch,
      checkAccess: CheckAccessUseCase(transport: transport, cache: cache, breaker: breaker),
      block: block,
      detectEnv: DetectEnvironmentUseCase(transport: transport, config: config),
      health: HealthCheckUseCase(transport: transport),
      queue: EventQueueUseCase(
        maxSize: config.queueSize,
        flushInterval: config.flushInterval,
        ingest: ingest,
        batch: batch,
      ),
    );
  }

  @override
  SpecValidationService get specValidator => _specSvc;

  @override
  Future<ArgosEvent> ingest(
    Map<String, dynamic> payload, [
    Map<String, dynamic>? metadata,
  ]) =>
      _ingest.execute(payload, metadata);

  @override
  Future<List<ArgosEvent>> ingestBatch(
    List<Map<String, dynamic>> payloads, [
    List<Map<String, dynamic>?>? metadatas,
  ]) =>
      _ingestBatch.execute(payloads, metadatas);

  @override
  void queueEvent(Map<String, dynamic> payload, [Map<String, dynamic>? metadata]) =>
      _queue.enqueue(payload, metadata);

  @override
  Future<(bool, String?)> isBlocked(String ip) => _checkAccess.isIpBlocked(ip);

  @override
  Future<(bool, String?)> isUserBlocked(String userId) =>
      _checkAccess.isUserBlocked(userId);

  @override
  Future<BlockStatus> checkAccess({String? ip, String? userId}) =>
      _checkAccess.checkAccess(ip: ip, userId: userId);

  @override
  Future<void> blockIp(String ip, String envId, [String? reason]) =>
      _block.blockIp(ip, envId, reason);

  @override
  Future<void> blockUser(String userId, String envId, [String? reason]) =>
      _block.blockUser(userId, envId, reason);

  @override
  Future<void> unblock(String entryId) => _block.unblock(entryId);

  @override
  Future<List<BlocklistEntry>> listBlocklist() => _block.list();

  @override
  Future<bool> healthCheck() => _health.execute();

  @override
  String normalizeVerdict(Map<String, dynamic> event) {
    final raw = event['signal'] ??
        event['verdict'] ??
        event['Verdict'] ??
        (event['decision'] as Map<String, dynamic>?)?['verdict'];
    return (raw?.toString() ?? '').toUpperCase();
  }

  @override
  bool isBlockedVerdict(Map<String, dynamic> event) =>
      normalizeVerdict(event) == 'BLOCK';

  @override
  void close() {
    _queue.stop();
    if (_ownsTransport) _transport.close();
  }
}

class _Wired {
  final ArgosConfig config;
  final ArgosTransport transport;
  final bool ownsTransport;
  final SpecValidationService specSvc;
  final IngestEventUseCase ingest;
  final IngestBatchUseCase ingestBatch;
  final CheckAccessUseCase checkAccess;
  final BlockEntityUseCase block;
  final DetectEnvironmentUseCase detectEnv;
  final HealthCheckUseCase health;
  final EventQueueUseCase queue;

  _Wired({
    required this.config,
    required this.transport,
    required this.ownsTransport,
    required this.specSvc,
    required this.ingest,
    required this.ingestBatch,
    required this.checkAccess,
    required this.block,
    required this.detectEnv,
    required this.health,
    required this.queue,
  });
}
