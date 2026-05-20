import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/configuration/argos_config.dart';
import '../../domain/errors/errors.dart';
import '../../domain/resilience/circuit_breaker.dart';
import '../../domain/resilience/retry_calculator.dart';
import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/transport_request.dart';
import '../../ports/outbound/transport_response.dart';

/// Default outbound transport adapter. Wraps `package:http`, applies the
/// SDK's headers, runs the retry loop, and feeds success/failure into the
/// circuit breaker.
class HttpArgosTransport implements ArgosTransport {
  final ArgosConfig _config;
  final CircuitBreaker _breaker;
  final RetryCalculator _retry;
  final http.Client _http;
  final bool _ownsHttp;

  HttpArgosTransport({
    required ArgosConfig config,
    required CircuitBreaker breaker,
    http.Client? httpClient,
  })  : _config = config,
        _breaker = breaker,
        _retry = RetryCalculator(
          strategy: config.retryStrategy,
          baseDelay: config.retryBaseDelay,
          maxDelay: config.retryMaxDelay,
          jitter: config.retryJitter,
        ),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  @override
  Future<TransportResponse> send(TransportRequest req) async {
    if (_breaker.isOpen) {
      throw const ArgosCircuitOpenError('Circuit is open');
    }
    final uri = Uri.parse(
        '${_config.baseUrl.replaceAll(RegExp(r'/$'), '')}${req.endpoint}');
    final headers = _buildHeaders(req.extraHeaders);
    final encoded = req.body == null ? null : jsonEncode(req.body);

    Object? lastError;
    for (var attempt = 0; attempt <= _config.maxRetries; attempt++) {
      try {
        http.Response res;
        switch (req.method) {
          case 'GET':
            res = await _http.get(uri, headers: headers).timeout(_config.timeout);
          case 'POST':
            res = await _http
                .post(uri, headers: headers, body: encoded)
                .timeout(_config.timeout);
          case 'PUT':
            res = await _http
                .put(uri, headers: headers, body: encoded)
                .timeout(_config.timeout);
          case 'DELETE':
            res = await _http.delete(uri, headers: headers).timeout(_config.timeout);
          default:
            throw ArgosError('Unsupported HTTP method: ${req.method}');
        }

        Duration? retryAfter;
        if (res.statusCode == 429) {
          final raw = int.tryParse(res.headers['retry-after'] ?? '60') ?? 60;
          retryAfter = Duration(seconds: raw);
        }

        if (res.statusCode >= 200 && res.statusCode < 300) {
          _breaker.recordSuccess();
          return TransportResponse(res.statusCode, res.body, retryAfter: retryAfter);
        }
        // Server-side errors feed the breaker (and trigger retry); other
        // non-2xx (auth, rate limit, client errors) flow straight through.
        if (res.statusCode >= 500 && attempt < _config.maxRetries) {
          await Future<void>.delayed(_retry.calculateDelay(attempt + 1));
          continue;
        }
        if (res.statusCode >= 500) {
          _breaker.recordFailure();
        }
        return TransportResponse(res.statusCode, res.body, retryAfter: retryAfter);
      } on TimeoutException catch (e) {
        lastError = ArgosTimeoutError(e.toString());
      } on SocketException catch (e) {
        lastError = ArgosTimeoutError(e.toString());
      } catch (e) {
        lastError = e is ArgosError ? e : ArgosError(e.toString());
      }

      if (attempt < _config.maxRetries) {
        await Future<void>.delayed(_retry.calculateDelay(attempt + 1));
      } else {
        _breaker.recordFailure();
      }
    }

    if (lastError is Exception) throw lastError;
    throw const ArgosError('Unknown transport error');
  }

  @override
  void close() {
    if (_ownsHttp) _http.close();
  }

  Map<String, String> _buildHeaders(Map<String, String>? extra) {
    final h = <String, String>{
      'Content-Type': 'application/json',
      'X-API-Key': _config.apiKey,
      'User-Agent': 'Argos-Dart-SDK/1.0.0',
      'X-Argos-Schema-Version': '2',
      if (_config.environmentId != null) 'X-Environment-ID': _config.environmentId!,
    };
    if (extra != null) h.addAll(extra);
    return h;
  }
}
