import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'errors.dart';
import 'core/circuit_breaker.dart';
import 'core/retry_calculator.dart';
import 'core/blocklist_cache.dart';
import 'core/event_queue.dart';
import 'models/event.dart';
import 'validation/spec_validator.dart';

class ArgosClient {
  final ArgosConfig config;

  late final CircuitBreaker _circuitBreaker;
  late final RetryCalculator _retry;
  late final BlocklistCache _blocklistCache;
  late final EventQueue _queue;
  late final SpecValidator specValidator;
  final http.Client _httpClient;

  ArgosClient(this.config, {http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client() {
    _circuitBreaker = CircuitBreaker(
      threshold: config.circuitBreakerThreshold,
      timeout: config.circuitBreakerTimeout,
    );
    _retry = RetryCalculator(
      strategy: config.retryStrategy,
      baseDelay: config.retryBaseDelay,
      maxDelay: config.retryMaxDelay,
      jitter: config.retryJitter,
    );
    _blocklistCache = BlocklistCache(ttl: config.blocklistCacheTtl);
    _queue = EventQueue(this, maxSize: config.queueSize, flushInterval: config.flushInterval);
    specValidator = SpecValidator(config.baseUrl, config.apiKey, httpClient: _httpClient);
    _queue.start();
    _initializeAsync();
    // Eagerly load the spec in the background; failures are swallowed.
    unawaited(specValidator.initialize());
  }

  // ── Public API ─────────────────────────────────────────────────────────────

  Future<ArgosEvent> ingest(
    Map<String, dynamic> payload, [
    Map<String, dynamic>? metadata,
  ]) async {
    if (_circuitBreaker.isOpen) throw const ArgosCircuitOpenError('Circuit is open');

    final meta = _normalizeMetadata(payload, metadata);
    await _validateSpecLocally(payload, meta);
    final response = await _rawRequest('POST', '/api/v1/ingest', {
      'payload': payload,
      'metadata': meta,
    });

    final event = ArgosEvent.fromJson(response);
    if (config.autoBlockOnBlock && event.isBlocked) {
      _autoBlockIp(meta['client_ip'] as String?, meta['env_id'] as String?);
    }
    return event;
  }

  Future<List<ArgosEvent>> ingestBatch(
    List<Map<String, dynamic>> payloads, [
    List<Map<String, dynamic>?>? metadatas,
  ]) async {
    if (_circuitBreaker.isOpen) throw const ArgosCircuitOpenError('Circuit is open');

    final events = await Future.wait(payloads.asMap().entries.map((e) async {
      final meta = _normalizeMetadata(e.value, metadatas?[e.key]);
      await _validateSpecLocally(e.value, meta);
      return {'payload': e.value, 'metadata': meta};
    }));

    final response = await _rawRequest('POST', '/api/v1/ingest/batch', {'events': events});

    final result = <ArgosEvent>[];
    if (response['event_ids'] is List) {
      for (var i = 0; i < (response['event_ids'] as List).length; i++) {
        result.add(ArgosEvent.fromJson({
          'id': response['event_ids'][i],
          'signal': 'ACCEPTED',
          'payload': payloads[i],
        }));
      }
    }
    return result;
  }

  void queueEvent(Map<String, dynamic> payload, [Map<String, dynamic>? metadata]) {
    _queue.enqueue(payload, metadata);
  }

  Future<(bool, String?)> isBlocked(String ip) async {
    final key = 'ip:$ip';
    final cached = _blocklistCache.get(key);
    if (cached != null) return cached;
    if (_circuitBreaker.isOpen) return (false, null);

    try {
      final response = await _rawRequest(
        'GET',
        '/api/v1/admin/blocklist/ip/check?ip=${Uri.encodeComponent(ip)}',
      );
      final blocked = response['blocked'] as bool? ?? false;
      final reason = response['reason'] as String?;
      _blocklistCache.set(key, blocked, reason);
      return (blocked, reason);
    } catch (_) {
      return (false, null);
    }
  }

  Future<(bool, String?)> isUserBlocked(String userId) async {
    final key = 'user:$userId';
    final cached = _blocklistCache.get(key);
    if (cached != null) return cached;
    if (_circuitBreaker.isOpen) return (false, null);

    try {
      final response = await _rawRequest(
        'GET',
        '/api/v1/admin/blocklist/user/check?user_id=${Uri.encodeComponent(userId)}',
      );
      final blocked = response['blocked'] as bool? ?? false;
      final reason = response['reason'] as String?;
      _blocklistCache.set(key, blocked, reason);
      return (blocked, reason);
    } catch (_) {
      return (false, null);
    }
  }

  Future<Map<String, dynamic>> checkAccess({String? ip, String? userId}) async {
    final status = <String, dynamic>{
      'blocked': false,
      'block_reason': null,
      'ip_blocked': false,
      'ip_reason': null,
      'user_blocked': false,
      'user_reason': null,
    };

    if (ip != null) {
      final (blocked, reason) = await isBlocked(ip);
      if (blocked) {
        status['ip_blocked'] = true;
        status['ip_reason'] = reason;
        status['blocked'] = true;
        status['block_reason'] = reason;
      }
    }

    if (userId != null) {
      final (blocked, reason) = await isUserBlocked(userId);
      if (blocked) {
        status['user_blocked'] = true;
        status['user_reason'] = reason;
        status['blocked'] = true;
        final existing = status['block_reason'] as String?;
        status['block_reason'] = existing != null ? '$existing; $reason' : reason;
      }
    }

    return status;
  }

  Future<void> blockIp(String ip, String envId, [String? reason]) async {
    await _rawRequest('POST', '/api/v1/admin/blocklist', {
      'type': 'ip',
      'value': ip,
      'environment_id': envId,
      'reason': reason ?? 'blocked by Argos SDK',
    });
  }

  Future<void> blockUser(String userId, String envId, [String? reason]) async {
    await _rawRequest('POST', '/api/v1/admin/blocklist', {
      'type': 'user',
      'value': userId,
      'environment_id': envId,
      'reason': reason ?? 'blocked by Argos SDK',
    });
  }

  Future<void> unblock(String entryId) async {
    await _rawRequest('DELETE', '/api/v1/admin/blocklist/${Uri.encodeComponent(entryId)}');
  }

  Future<dynamic> listBlocklist() async {
    try {
      return await _rawRequest('GET', '/api/v1/admin/blocklist');
    } catch (_) {
      return <dynamic>[];
    }
  }

  Future<bool> healthCheck() async {
    try {
      await _rawRequest('GET', '/health');
      return true;
    } catch (_) {
      return false;
    }
  }

  String normalizeVerdict(Map<String, dynamic> event) {
    final raw = event['signal'] ??
        event['verdict'] ??
        event['Verdict'] ??
        (event['decision'] as Map<String, dynamic>?)?['verdict'];
    return (raw?.toString() ?? '').toUpperCase();
  }

  bool isBlockedVerdict(Map<String, dynamic> event) =>
      normalizeVerdict(event) == 'BLOCK';

  void close() {
    _queue.stop();
    _httpClient.close();
  }

  // ── Private ────────────────────────────────────────────────────────────────

  void _initializeAsync() {
    Future(() async {
      try {
        if (config.environmentId == null) {
          final uri = Uri.parse('${config.baseUrl}/api/v1/me');
          final res = await _httpClient
              .get(uri, headers: _baseHeaders())
              .timeout(const Duration(seconds: 3));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            if (data['environment_id'] != null) {
              config.environmentId = data['environment_id'] as String;
            }
          }
        }
      } catch (_) {}
    });
  }

  Future<Map<String, dynamic>> _rawRequest(
    String method,
    String endpoint, [
    Map<String, dynamic>? body,
  ]) async {
    final uri = Uri.parse('${config.baseUrl.replaceAll(RegExp(r'/$'), '')}$endpoint');
    Exception? lastError;

    for (var attempt = 0; attempt <= config.maxRetries; attempt++) {
      try {
        final headers = _baseHeaders();
        http.Response res;

        switch (method) {
          case 'GET':
            res = await _httpClient.get(uri, headers: headers).timeout(config.timeout);
          case 'POST':
            res = await _httpClient
                .post(uri, headers: headers, body: jsonEncode(body))
                .timeout(config.timeout);
          case 'DELETE':
            res = await _httpClient.delete(uri, headers: headers).timeout(config.timeout);
          default:
            throw ArgosError('Unsupported HTTP method: $method');
        }

        if (res.statusCode >= 200 && res.statusCode < 300) {
          _circuitBreaker.recordSuccess();
          return res.body.isEmpty ? {} : jsonDecode(res.body) as Map<String, dynamic>;
        }

        if (res.statusCode == 401) {
          throw ArgosAuthenticationError('Invalid API key', 401, res.body);
        }

        if (res.statusCode == 403) {
          if (endpoint.contains('/ingest')) {
            final parsed = res.body.isEmpty
                ? <String, dynamic>{}
                : jsonDecode(res.body) as Map<String, dynamic>;
            parsed.putIfAbsent('signal', () => 'BLOCK');
            return parsed;
          }
          throw ArgosAuthenticationError('Access denied', 403, res.body);
        }

        if (res.statusCode == 429) {
          final retryAfter = Duration(
              seconds: int.tryParse(res.headers['retry-after'] ?? '60') ?? 60);
          throw ArgosRateLimitError('Rate limit exceeded', 429, res.body, retryAfter);
        }

        if (res.statusCode >= 500) {
          throw ArgosServerError('Server error ${res.statusCode}', res.statusCode, res.body);
        }

        throw ArgosHttpError('HTTP ${res.statusCode}', res.statusCode, res.body);
      } on ArgosAuthenticationError {
        rethrow;
      } on ArgosRateLimitError {
        rethrow;
      } on TimeoutException catch (e) {
        lastError = ArgosTimeoutError(e.toString());
      } on SocketException catch (e) {
        lastError = ArgosTimeoutError(e.toString());
      } on ArgosError catch (e) {
        lastError = e;
      } catch (e) {
        lastError = ArgosError(e.toString());
      }

      if (attempt < config.maxRetries) {
        await Future<void>.delayed(_retry.calculateDelay(attempt + 1));
      } else {
        _circuitBreaker.recordFailure();
      }
    }

    throw lastError ?? const ArgosError('Unknown error occurred');
  }

  Map<String, String> _baseHeaders() => {
        'Content-Type': 'application/json',
        'X-API-Key': config.apiKey,
        'User-Agent': 'Argos-Dart-SDK/1.0.0',
        'X-Argos-Schema-Version': '2',
        if (config.environmentId != null) 'X-Environment-ID': config.environmentId!,
      };

  Map<String, dynamic> _normalizeMetadata(
    Map<String, dynamic> payload,
    Map<String, dynamic>? metadata,
  ) {
    final m = Map<String, dynamic>.from(metadata ?? {});

    if (!m.containsKey('env_id') && config.environmentId != null) {
      m['env_id'] = config.environmentId;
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

  void _autoBlockIp(String? ip, String? envId) {
    if (ip == null) return;
    _blocklistCache.set('ip:$ip', true, 'Auto-blocked: BLOCK verdict');
    Future(() async {
      try {
        String? resolvedEnvId = envId;
        if (resolvedEnvId == null) {
          for (var i = 0; i < 5; i++) {
            await Future<void>.delayed(const Duration(seconds: 1));
            if (config.environmentId != null) {
              resolvedEnvId = config.environmentId;
              break;
            }
          }
        }
        if (resolvedEnvId != null) {
          await blockIp(ip, resolvedEnvId, 'Auto-blocked: BLOCK verdict');
        }
      } catch (_) {}
    });
  }

  Future<void> _validateSpecLocally(
    Map<String, dynamic> payload,
    Map<String, dynamic> meta,
  ) async {
    try {
      final event = payload['event'] as Map<String, dynamic>?;
      final method = event?['method'] as String?;
      final path = event?['path'] as String?;
      if (method == null || path == null) return;

      final data = payload['data'] as Map<String, dynamic>?;
      final headers = (data?['headers'] as Map?)?.cast<String, dynamic>().map(
            (k, v) => MapEntry(k, v?.toString() ?? ''),
          ) ?? <String, String>{};
      final query = (data?['query'] as Map?)?.cast<String, dynamic>().map(
            (k, v) => MapEntry(k, v?.toString() ?? ''),
          ) ?? <String, String>{};
      final body = data?['body'] as String?;

      final result = await specValidator.validate(
        method: method,
        path: path,
        headers: headers,
        query: query,
        body: body,
      );
      if (result != null) {
        meta['sdk_validation'] = jsonEncode(result.toJson());
      }
    } catch (_) {
      // Fail open
    }
  }
}
