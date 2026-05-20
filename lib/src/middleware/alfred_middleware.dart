// Alfred middleware integration.
// Requires `alfred: ^1.1.0` (or compatible) in your pubspec.yaml.
//
// Usage:
//   final app = Alfred();
//   app.all('*', createAlfredMiddleware(argosClient));
//   app.post('/api/todos', (req, res) async {
//     final body = argosBody(req);          // ← cached by middleware
//     ...
//   });
//
// ─── Why this file is shaped this way ────────────────────────────────────
// Alfred exposes dart:io's HttpRequest directly. Its body stream can only
// be consumed once. The middleware must consume the body to ship it to
// Argos for analysis — which would leave the route handler with an empty
// stream.
//
// We solve that by buffering the body in an `Expando` keyed by the
// `HttpRequest` object, and exposing [argosBody] for handlers to read the
// cached value without touching the (already-drained) stream.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../composition/argos_client.dart';
import '../domain/events/payload_builder.dart';
import 'shelf_middleware.dart' show MiddlewareMode;

/// Per-request body cache, populated by the middleware when
/// `includeBody: true`. Handlers read it via [argosBody].
///
/// Storage is an [Expando] so the cache disappears automatically once the
/// request finishes and Dart's GC collects the object.
final Expando<String> _bodyCache = Expando<String>('argos.alfred.body');

/// Returns the request body that the Argos middleware buffered for this
/// request, or `null` if the middleware didn't read it
/// (e.g. `includeBody: false`, GET requests, or no body was sent).
///
/// This is the only safe way for an Alfred handler to read the body when
/// the Argos middleware is in front of it — calling `utf8.decoder.bind(req)`
/// directly would yield an empty string because the middleware already
/// drained the stream.
String? argosBody(HttpRequest req) => _bodyCache[req];

/// Creates an Alfred middleware that ingests every request through Argos.
///
/// Alfred middleware signature: `FutureOr callback(HttpRequest req, HttpResponse res)`.
/// Returning `null` continues to the next handler; writing a response (and
/// closing it) short-circuits the chain.
FutureOr<dynamic> Function(HttpRequest req, HttpResponse res) createAlfredMiddleware(
  ArgosClient client, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  List<String> excludePaths = const ['/health', '/metrics', '/_health', '/favicon.ico'],
  bool includeBody = true,
  bool includeHeaders = true,
  String identityHeader = 'x-user-id',
}) {
  final modeName = mode == MiddlewareMode.sync ? 'sync' : 'async';

  return (HttpRequest req, HttpResponse res) async {
    if (excludePaths.any((p) => req.uri.path.startsWith(p))) return null;

    final clientIp = _extractClientIp(req);
    final userId   = _extractUserId(req, identityHeader);

    // ── 1. blocklist check (fast path) ──
    if (checkBlocklist) {
      final status = await client.checkAccess(ip: clientIp, userId: userId);
      if (status.blocked) {
        await _sendBlocked(res, status.blockReason ?? 'blocked by Argos');
        return null;
      }
    }

    // ── 2. drain body once, cache for the handler ──
    final bodyStr = includeBody ? await _readAndCacheBody(req) : '';

    // ── 3. build the packet + send ──
    final headers = includeHeaders ? _extractHeaders(req) : <String, String>{};
    final packet  = buildPacket(
      method: req.method,
      path: req.uri.path,
      query: req.uri.queryParameters,
      userId: userId,
      clientIp: clientIp,
      userAgent: req.headers.value('user-agent') ?? '',
      source: 'middleware-alfred-$modeName',
      environmentId: client.config.environmentId,
      body: bodyStr,
      headers: headers,
    );

    final payload  = packet['payload']  as Map<String, dynamic>;
    final metadata = packet['metadata'] as Map<String, dynamic>;

    if (mode == MiddlewareMode.sync) {
      try {
        final event = await client.ingest(payload, metadata);
        if (event.isBlocked) {
          final reason = (event.decision?['reason'] as String?) ??
              'Request blocked by Argos security policy';
          await _sendBlocked(res, reason);
          return null;
        }
        _setVerdictHeaders(res, event.verdict, event.decision?['reason'] as String?);
      } catch (_) {
        // Fail open — never let an Argos error break the host app.
      }
    } else {
      client.queueEvent(payload, metadata);
      _setVerdictHeaders(res, 'allow', 'async_pending');
    }

    return null; // continue to next handler
  };
}

// ────────────────────────────────────────────────────────────────────────
// Helpers — pure framework-shaping, no business logic.
// ────────────────────────────────────────────────────────────────────────

String _extractClientIp(HttpRequest req) {
  final forwarded = req.headers.value('x-forwarded-for');
  if (forwarded != null && forwarded.isNotEmpty) {
    return forwarded.split(',').first.trim();
  }
  return req.headers.value('x-real-ip') ??
      req.connectionInfo?.remoteAddress.address ??
      '127.0.0.1';
}

String _extractUserId(HttpRequest req, String identityHeader) =>
    req.headers.value(identityHeader) ??
    req.headers.value('x-user-id') ??
    'anonymous';

Map<String, String> _extractHeaders(HttpRequest req) {
  final out = <String, String>{};
  req.headers.forEach((name, values) {
    if (values.isNotEmpty) out[name] = values.first;
  });
  return out;
}

Future<String> _readAndCacheBody(HttpRequest req) async {
  try {
    final bytes = await req.expand((chunk) => chunk).toList();
    final body  = utf8.decode(bytes);
    _bodyCache[req] = body;
    return body;
  } catch (_) {
    return '';
  }
}

void _setVerdictHeaders(HttpResponse res, String verdict, String? reason) {
  res.headers.set('x-argos-verdict', verdict);
  if (reason != null && reason.isNotEmpty) {
    res.headers.set('x-argos-reason', reason);
  }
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
