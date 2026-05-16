// Conduit (formerly Aqueduct) middleware integration.
// Requires: conduit: ^4.0.0 in your pubspec.yaml
//
// Usage in your ApplicationChannel:
//   @override
//   Controller get entryPoint {
//     final router = Router();
//     return ArgosConduitMiddleware(argosClient)
//         ..link(() => router)
//         ..link(() => MyController());
//   }
//
// NOTE: This file uses dynamic types for Conduit classes so that this package
// compiles without conduit in its own dependencies. Users must add conduit
// to their own pubspec.yaml.

import 'dart:convert';

import '../client.dart';
import '../utils/payload_builder.dart';
import 'shelf_middleware.dart' show MiddlewareMode;

/// A Conduit middleware controller that intercepts every request through Argos.
///
/// Extend or instantiate this in your [ApplicationChannel.entryPoint].
/// It passes the request to the next linked controller when allowed,
/// and returns a 403 response when blocked.
class ArgosConduitMiddleware {
  final ArgosClient client;
  final MiddlewareMode mode;
  final bool checkBlocklist;
  final List<String> excludePaths;
  final bool includeBody;
  final String identityHeader;

  ArgosConduitMiddleware(
    this.client, {
    this.mode = MiddlewareMode.async_,
    this.checkBlocklist = true,
    this.excludePaths = const ['/health', '/metrics', '/_health', '/favicon.ico'],
    this.includeBody = true,
    this.identityHeader = 'x-user-id',
  });

  /// Call this from your Conduit [Controller.handle] override.
  ///
  /// Returns `null` to pass through, or a Map with statusCode/body/headers
  /// to short-circuit with a blocked response.
  Future<Map<String, dynamic>?> process(dynamic request) async {
    // request is conduit.Request
    final raw = request.raw as dynamic; // dart:io HttpRequest
    final path = (raw.uri as Uri).path;

    if (excludePaths.any((p) => path.startsWith(p))) return null;

    final clientIp =
        (raw.headers.value('x-forwarded-for') as String?)
                ?.split(',')
                .first
                .trim() ??
            (raw.connectionInfo?.remoteAddress.address as String?) ??
            '127.0.0.1';
    final userId =
        (raw.headers.value(identityHeader) ?? 'anonymous') as String;

    if (checkBlocklist) {
      final status =
          await client.checkAccess(ip: clientIp, userId: userId);
      if (status['blocked'] == true) {
        return _blockPayload(
            status['block_reason'] as String? ?? 'blocked by Argos');
      }
    }

    String bodyStr = '';
    if (includeBody) {
      try {
        final body = request.body as dynamic;
        await body.decode();
        bodyStr = (body.asString() as dynamic).toString();
      } catch (_) {}
    }

    final packet = buildPacket(
      method: raw.method as String,
      path: path,
      query: Map<String, String>.from(
          (raw.uri as Uri).queryParameters.map((k, v) => MapEntry(k, v))),
      userId: userId,
      clientIp: clientIp,
      userAgent: (raw.headers.value('user-agent') ?? '') as String,
      source: 'middleware-conduit-${mode == MiddlewareMode.sync ? 'sync' : 'async'}',
      environmentId: client.config.environmentId,
      body: bodyStr,
    );

    if (mode == MiddlewareMode.sync) {
      try {
        final event = await client.ingest(
          packet['payload'] as Map<String, dynamic>,
          packet['metadata'] as Map<String, dynamic>,
        );
        if (event.isBlocked) {
          return _blockPayload(
            event.decision?['reason'] as String? ?? 'Blocked by Argos',
          );
        }
      } catch (_) {}
    } else {
      client.queueEvent(
        packet['payload'] as Map<String, dynamic>,
        packet['metadata'] as Map<String, dynamic>,
      );
    }

    return null; // pass through
  }

  Map<String, dynamic> _blockPayload(String reason) => {
        'statusCode': 403,
        'headers': {
          'content-type': 'application/json',
          'x-argos-verdict': 'BLOCK',
          'x-argos-reason': reason,
        },
        'body': jsonEncode({'error': 'blocked', 'reason': reason}),
      };
}
