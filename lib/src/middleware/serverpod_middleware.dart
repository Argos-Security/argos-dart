// Serverpod integration.
// Requires: serverpod: ^2.0.0 in your pubspec.yaml
//
// Serverpod uses an RPC-based architecture — there is no per-request HTTP
// middleware chain like Shelf/Express. Instead, you guard each endpoint method
// by calling [argosCheckSession] at the top of the method, OR you wrap calls
// using [argosGuard].
//
// Usage 1 — guard a single endpoint method:
//
//   class TodoEndpoint extends Endpoint {
//     final ArgosClient _argos;
//     TodoEndpoint(this._argos);
//
//     Future<List<Todo>> getTodos(Session session) async {
//       await argosCheckSession(_argos, session);
//       return Todo.db.find(session);
//     }
//   }
//
// Usage 2 — wrap a handler:
//
//   Future<List<Todo>> getTodos(Session session) =>
//       argosGuard(_argos, session, () async => Todo.db.find(session));
//
// On BLOCK verdict, both functions throw [ArgosBlockedException] which you
// can rethrow or convert to a response.

import 'dart:async';

import '../composition/argos_client.dart';
import '../domain/events/payload_builder.dart';
import 'shelf_middleware.dart' show MiddlewareMode;

/// Thrown when Argos determines a Serverpod session should be blocked.
class ArgosBlockedException implements Exception {
  final String reason;
  ArgosBlockedException(this.reason);

  @override
  String toString() => 'ArgosBlockedException: $reason';
}

/// Runs an Argos security check against a Serverpod [Session].
///
/// Pass [session] as `dynamic` to avoid importing the `serverpod` package here.
/// Throws [ArgosBlockedException] if the request is blocked.
Future<void> argosCheckSession(
  ArgosClient client,
  dynamic session, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  bool includeBody = true,
  String identityHeader = 'x-user-id',
}) async {
  // Serverpod Session has:
  //   session.httpRequest    -> HttpRequest? (from dart:io)
  //   session.userId         -> int?  (authenticated user)
  //   session.endpointName   -> String
  //   session.methodName     -> String

  final httpRequest = session.httpRequest as dynamic;
  final endpointName = (session.endpointName as String?) ?? 'unknown';
  final methodName = (session.methodName as String?) ?? 'unknown';

  String clientIp = '127.0.0.1';
  String userAgent = '';
  Map<String, String> headers = {};

  if (httpRequest != null) {
    clientIp =
        (httpRequest.headers.value('x-forwarded-for') as String?)
                ?.split(',')
                .first
                .trim() ??
            (httpRequest.connectionInfo?.remoteAddress.address as String?) ??
            '127.0.0.1';
    userAgent = (httpRequest.headers.value('user-agent') as String?) ?? '';
    final headerMap = <String, String>{};
    httpRequest.headers.forEach((String name, List<String> values) {
      if (values.isNotEmpty) headerMap[name] = values.first;
    });
    headers = headerMap;
  }

  // Prefer Serverpod's authenticated userId, fall back to header
  final userId = (session.userId as int?)?.toString() ??
      headers[identityHeader] ??
      'anonymous';

  if (checkBlocklist) {
    final status = await client.checkAccess(ip: clientIp, userId: userId);
    if (status.blocked) {
      throw ArgosBlockedException(
          status.blockReason ?? 'blocked by Argos');
    }
  }

  final packet = buildPacket(
    method: 'CALL',
    path: '/$endpointName/$methodName',
    query: const {},
    userId: userId,
    clientIp: clientIp,
    userAgent: userAgent,
    source: 'middleware-serverpod-${mode == MiddlewareMode.sync ? 'sync' : 'async'}',
    environmentId: client.config.environmentId,
    body: '',
    headers: headers,
  );

  if (mode == MiddlewareMode.sync) {
    try {
      final event = await client.ingest(
        packet['payload'] as Map<String, dynamic>,
        packet['metadata'] as Map<String, dynamic>,
      );
      if (event.isBlocked) {
        throw ArgosBlockedException(
            event.decision?['reason'] as String? ?? 'Blocked by Argos');
      }
    } on ArgosBlockedException {
      rethrow;
    } catch (_) {
      // Fail open for other errors
    }
  } else {
    client.queueEvent(
      packet['payload'] as Map<String, dynamic>,
      packet['metadata'] as Map<String, dynamic>,
    );
  }
}

/// Convenience wrapper that runs [argosCheckSession] then [handler].
///
/// Re-throws [ArgosBlockedException] on block.
Future<T> argosGuard<T>(
  ArgosClient client,
  dynamic session,
  Future<T> Function() handler, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  String identityHeader = 'x-user-id',
}) async {
  await argosCheckSession(
    client,
    session,
    mode: mode,
    checkBlocklist: checkBlocklist,
    identityHeader: identityHeader,
  );
  return handler();
}
