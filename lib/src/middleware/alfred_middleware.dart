// Alfred middleware integration.
// Requires: alfred: ^2.0.0 in your pubspec.yaml
//
// Usage:
//   final app = Alfred();
//   app.all('*', createAlfredMiddleware(argosClient));
//   app.get('/api/todos', (req, res) async => todos);
//
// NOTE: This file uses dart:io HttpRequest/HttpResponse directly since Alfred
// exposes the raw dart:io types, without requiring alfred in this package's deps.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../client.dart';
import '../utils/payload_builder.dart';
import 'shelf_middleware.dart' show MiddlewareMode;

/// Creates an Alfred-compatible middleware callback.
///
/// Alfred middleware signature: `FutureOr callback(HttpRequest req, HttpResponse res)`
/// Return `null` to continue to the next handler, or throw to short-circuit.
FutureOr<dynamic> Function(HttpRequest req, HttpResponse res) createAlfredMiddleware(
  ArgosClient client, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  List<String> excludePaths = const ['/health', '/metrics', '/_health', '/favicon.ico'],
  bool includeBody = true,
  String identityHeader = 'x-user-id',
}) {
  return (HttpRequest req, HttpResponse res) async {
    if (excludePaths.any((p) => req.uri.path.startsWith(p))) return null;

    final clientIp =
        (req.headers.value('x-forwarded-for')?.split(',').first.trim()) ??
            req.connectionInfo?.remoteAddress.address ??
            '127.0.0.1';
    final userId = req.headers.value(identityHeader) ?? 'anonymous';

    if (checkBlocklist) {
      final status = await client.checkAccess(ip: clientIp, userId: userId);
      if (status['blocked'] == true) {
        await _sendBlocked(res, status['block_reason'] as String? ?? 'blocked by Argos');
        return null;
      }
    }

    String bodyStr = '';
    if (includeBody) {
      try {
        final bytes = await req.expand((chunk) => chunk).toList();
        bodyStr = utf8.decode(bytes);
      } catch (_) {}
    }

    final headerMap = <String, String>{};
    req.headers.forEach((name, values) {
      if (values.isNotEmpty) headerMap[name] = values.first;
    });

    final packet = buildPacket(
      method: req.method,
      path: req.uri.path,
      query: req.uri.queryParameters,
      userId: userId,
      clientIp: clientIp,
      userAgent: req.headers.value('user-agent') ?? '',
      source: 'middleware-alfred-${mode == MiddlewareMode.sync ? 'sync' : 'async'}',
      environmentId: client.config.environmentId,
      body: bodyStr,
      headers: headerMap,
    );

    if (mode == MiddlewareMode.sync) {
      try {
        final event = await client.ingest(
          packet['payload'] as Map<String, dynamic>,
          packet['metadata'] as Map<String, dynamic>,
        );
        if (event.isBlocked) {
          await _sendBlocked(
              res, event.decision?['reason'] as String? ?? 'Blocked by Argos');
          return null;
        }
      } catch (_) {}
    } else {
      client.queueEvent(
        packet['payload'] as Map<String, dynamic>,
        packet['metadata'] as Map<String, dynamic>,
      );
    }

    return null; // continue to next handler
  };
}

Future<void> _sendBlocked(HttpResponse res, String reason) async {
  res.statusCode = 403;
  res.headers.set('content-type', 'application/json');
  res.headers.set('x-argos-verdict', 'BLOCK');
  res.headers.set('x-argos-reason', reason);
  res.write(jsonEncode({'error': 'blocked', 'reason': reason}));
  await res.flush();
  await res.close();
}
