import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../client.dart';
import '../utils/payload_builder.dart';

enum MiddlewareMode { sync, async_ }

extension on MiddlewareMode {
  String get name => this == MiddlewareMode.sync ? 'sync' : 'async';
}

Middleware createShelfMiddleware(
  ArgosClient client, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  List<String> excludePaths = const ['/health', '/metrics', '/_health', '/favicon.ico'],
  bool includeBody = true,
  bool includeHeaders = true,
  String identityHeader = 'x-user-id',
}) {
  return (Handler inner) => (Request request) async {
        if (excludePaths.any((p) => request.requestedUri.path.startsWith(p))) {
          return inner(request);
        }

        final clientIp = _extractIp(request);
        final userId = request.headers[identityHeader] ??
            request.headers['x-user-id'] ??
            'anonymous';

        if (checkBlocklist) {
          final status =
              await client.checkAccess(ip: clientIp, userId: userId);
          if (status['blocked'] == true) {
            return _blockedResponse(
                status['block_reason'] as String? ?? 'blocked by Argos');
          }
        }

        String bodyStr = '';
        Request requestForDownstream = request;
        if (includeBody) {
          bodyStr = await request.readAsString();
          requestForDownstream = request.change(body: bodyStr);
        }

        final headers = includeHeaders
            ? Map<String, String>.from(request.headers)
            : <String, String>{};

        final packet = buildPacket(
          method: request.method,
          path: request.requestedUri.path,
          query: request.requestedUri.queryParameters,
          userId: userId,
          clientIp: clientIp,
          userAgent: request.headers['user-agent'] ?? '',
          source: 'middleware-shelf-${mode.name}',
          environmentId: client.config.environmentId,
          body: bodyStr,
          headers: headers,
        );

        Map<String, dynamic>? argosEvent;
        String verdict = '';

        if (mode == MiddlewareMode.sync) {
          try {
            final event = await client.ingest(
              packet['payload'] as Map<String, dynamic>,
              packet['metadata'] as Map<String, dynamic>,
            );
            argosEvent = event.toJson();
            if (event.isBlocked) {
              final reason = (event.decision?['reason'] as String?) ??
                  'Request blocked by Argos security policy';
              return _blockedResponse(reason);
            }
            verdict = client.normalizeVerdict(argosEvent);
          } catch (_) {}
        } else {
          client.queueEvent(
            packet['payload'] as Map<String, dynamic>,
            packet['metadata'] as Map<String, dynamic>,
          );
        }

        final response = await inner(requestForDownstream);

        final extraHeaders = <String, Object>{};
        if (verdict.isNotEmpty) {
          extraHeaders['x-argos-verdict'] = verdict;
          final reason =
              argosEvent?['decision'] is Map
                  ? (argosEvent!['decision'] as Map)['reason'] as String?
                  : null;
          if (reason != null) extraHeaders['x-argos-reason'] = reason;
        } else if (mode == MiddlewareMode.async_) {
          extraHeaders['x-argos-verdict'] = 'allow';
          extraHeaders['x-argos-reason'] = 'async_pending';
        }

        if (extraHeaders.isEmpty) return response;

        final merged = Map<String, Object>.from(response.headers);
        merged.addAll(extraHeaders);
        return response.change(headers: merged);
      };
}

Response _blockedResponse(String reason) => Response(
      403,
      body: jsonEncode({'error': 'blocked', 'reason': reason}),
      headers: {
        'content-type': 'application/json',
        'x-argos-verdict': 'BLOCK',
        'x-argos-reason': reason,
      },
    );

String _extractIp(Request request) {
  final forwarded = request.headers['x-forwarded-for'];
  if (forwarded != null && forwarded.isNotEmpty) {
    return forwarded.split(',').first.trim();
  }
  return request.headers['x-real-ip'] ?? '127.0.0.1';
}
