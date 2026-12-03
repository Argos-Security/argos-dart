import 'dart:async';
import 'dart:convert';

import '../../domain/caching/blocklist_cache.dart';
import '../../domain/configuration/argos_config.dart';
import '../../domain/events/event_normalizer.dart';
import '../../domain/models/event.dart';
import '../../domain/models/verdict.dart';
import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/diagnostics.dart';
import '../../ports/outbound/transport_request.dart';
import '../services/response_interpreter.dart';
import '../services/spec_validation_service.dart';
import 'block_entity_use_case.dart';

/// Ingest one event. Composes: metadata normalization → spec validation →
/// transport → optional auto-block.
class IngestEventUseCase {
  final ArgosConfig _config;
  final ArgosTransport _transport;
  final SpecValidationService _spec;
  final BlocklistCache _cache;
  final BlockEntityUseCase _block;
  final Diagnostics _diag;

  IngestEventUseCase({
    required ArgosConfig config,
    required ArgosTransport transport,
    required SpecValidationService spec,
    required BlocklistCache cache,
    required BlockEntityUseCase block,
    required Diagnostics diagnostics,
  })  : _config = config,
        _transport = transport,
        _spec = spec,
        _cache = cache,
        _block = block,
        _diag = diagnostics;

  Future<ArgosEvent> execute(
    Map<String, dynamic> payload,
    Map<String, dynamic>? metadata,
  ) async {
    final meta = EventNormalizer.normalize(
      payload,
      metadata,
      environmentId: _config.environmentId,
    );
    final normalized = EventNormalizer.normalizePayload(payload, metadata: meta);
    await _attachSpecValidation(normalized, meta);

    final res = await _transport.send(TransportRequest(
      'POST',
      '/api/v1/ingest',
      body: {'payload': normalized, 'metadata': meta},
    ));

    final parsed = ResponseInterpreter.interpretIngest(res);
    final event = ArgosEvent.fromJson(parsed);

    if (_config.autoBlockOnBlock && Verdict.isBlock(event.verdict)) {
      _queueAutoBlock(meta);
    }
    return event;
  }

  Future<void> _attachSpecValidation(
    Map<String, dynamic> payload,
    Map<String, dynamic> meta,
  ) async {
    try {
      final event = payload['event'] as Map?;
      final method = event?['method'] as String?;
      final path = event?['path'] as String?;
      if (method == null || path == null) return;

      final data = payload['data'] as Map?;
      final headers = (data?['headers'] as Map?)?.cast<String, dynamic>().map(
            (k, v) => MapEntry(k, v?.toString() ?? ''),
          ) ?? <String, String>{};
      final query = (data?['query'] as Map?)?.cast<String, dynamic>().map(
            (k, v) => MapEntry(k, v?.toString() ?? ''),
          ) ?? <String, String>{};
      final body = data?['body'] as String?;

      final result = await _spec.validate(
        method: method,
        path: path,
        headers: headers,
        query: query,
        body: body,
      );
      if (result != null) meta['sdk_validation'] = jsonEncode(result.toJson());
    } catch (e) {
      _diag.warn('Event local validation error: $e');
    }
  }

  void _queueAutoBlock(Map<String, dynamic> meta) {
    final ip = meta['client_ip'] as String?;
    if (ip == null) return;
    _cache.set('ip:$ip', true, 'Auto-blocked: BLOCK verdict');

    unawaited(Future(() async {
      try {
        String? envId = meta['env_id'] as String? ?? _config.environmentId;
        // wait up to 5s for env_id to be detected if still missing
        for (var i = 0; i < 5 && envId == null; i++) {
          await Future<void>.delayed(const Duration(seconds: 1));
          envId = _config.environmentId;
        }
        if (envId != null) {
          await _block.blockIp(ip, envId, 'Auto-blocked: BLOCK verdict');
        }
      } catch (e) {
        _diag.error('Auto-block failed for IP $ip: $e');
      }
    }));
  }
}
