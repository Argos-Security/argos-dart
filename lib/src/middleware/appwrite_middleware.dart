// Appwrite Cloud Functions integration.
// No additional package needed — Appwrite passes req/res as dynamic objects.
//
// Appwrite Dart runtime handler signature:
//   Future start(final req, final res) async
//
// Usage:
//   import 'package:argos_sdk/argos_sdk.dart';
//
//   final _argos = ArgosClient(ArgosConfig(apiKey: Platform.environment['ARGOS_API_KEY']!));
//
//   Future start(final req, final res) => wrapAppwriteHandler(_argos, _handler)(req, res);
//
//   Future _handler(dynamic req, dynamic res) async {
//     return res.json({'result': 'success'});
//   }

import 'dart:async';

import '../composition/argos_client.dart';
import '../domain/events/payload_builder.dart';
import 'shelf_middleware.dart' show MiddlewareMode;

typedef AppwriteHandler = Future<dynamic> Function(dynamic req, dynamic res);

/// Wraps an Appwrite Cloud Function handler with Argos security inspection.
AppwriteHandler wrapAppwriteHandler(
  ArgosClient client,
  AppwriteHandler handler, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  List<String> excludePaths = const ['/health', '/_health'],
  bool includeBody = true,
}) {
  return (dynamic req, dynamic res) async {
    final path = (req.path as String?) ?? '/';

    if (excludePaths.any((p) => path.startsWith(p))) {
      return handler(req, res);
    }

    final rawHeaders = req.headers;
    final headers = rawHeaders is Map
        ? Map<String, String>.from(
            rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString())))
        : <String, String>{};

    final clientIp =
        headers['x-forwarded-for']?.split(',').first.trim() ?? '127.0.0.1';
    final userId = headers['x-user-id'] ?? 'anonymous';
    final method = (req.method as String?) ?? 'GET';
    final bodyStr =
        includeBody ? ((req.body as String?) ?? '') : '';

    final rawQuery = req.query;
    final query = rawQuery is Map
        ? Map<String, String>.from(
            rawQuery.map((k, v) => MapEntry(k.toString(), v.toString())))
        : <String, String>{};

    if (checkBlocklist) {
      try {
        final status =
            await client.checkAccess(ip: clientIp, userId: userId);
        if (status.blocked) {
          return res.json(
            {'error': 'blocked', 'reason': status.blockReason ?? 'blocked by Argos'},
            403,
          );
        }
      } catch (_) {}
    }

    final packet = buildPacket(
      method: method,
      path: path,
      query: query,
      userId: userId,
      clientIp: clientIp,
      userAgent: headers['user-agent'] ?? '',
      source: 'middleware-appwrite-${mode == MiddlewareMode.sync ? 'sync' : 'async'}',
      environmentId: client.config.environmentId,
      body: bodyStr,
      headers: headers,
    );

    if (mode == MiddlewareMode.sync) {
      try {
        final event = await client.ingest(
          packet['payload'] as Map<String, dynamic>,
          packet['metadata'] as Map<String, dynamic>,
        );
        if (event.isBlocked) {
          return res.json(
            {
              'error': 'blocked',
              'reason':
                  event.decision?['reason'] ?? 'Blocked by Argos',
            },
            403,
          );
        }
      } catch (_) {}
    } else {
      client.queueEvent(
        packet['payload'] as Map<String, dynamic>,
        packet['metadata'] as Map<String, dynamic>,
      );
    }

    return handler(req, res);
  };
}
