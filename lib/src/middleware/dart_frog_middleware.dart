// Dart Frog middleware integration.
// Requires: dart_frog: ^1.0.0 in your pubspec.yaml
//
// Dart Frog is built on top of Shelf.  Use .use() to attach Shelf middleware:
//
//   // routes/_middleware.dart
//   import 'package:argos_sdk/argos_sdk.dart';
//
//   Handler middleware(Handler handler) =>
//       handler.use(createArgosShelfMiddleware(client));
//
// The function below is a convenience alias that makes the intent explicit.

import 'package:shelf/shelf.dart';

import '../composition/argos_client.dart';
import 'shelf_middleware.dart';

export 'shelf_middleware.dart' show MiddlewareMode, createShelfMiddleware;

/// Returns a Shelf [Middleware] ready to be used inside a Dart Frog route file
/// via `handler.use(createArgosShelfMiddleware(client))`.
///
/// This is identical to [createShelfMiddleware] but named to make Dart Frog
/// usage explicit.
Middleware createArgosShelfMiddleware(
  ArgosClient client, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  List<String> excludePaths = const ['/health', '/metrics', '/_health', '/favicon.ico'],
  bool includeBody = true,
  bool includeHeaders = true,
  String identityHeader = 'x-user-id',
}) =>
    createShelfMiddleware(
      client,
      mode: mode,
      checkBlocklist: checkBlocklist,
      excludePaths: excludePaths,
      includeBody: includeBody,
      includeHeaders: includeHeaders,
      identityHeader: identityHeader,
    );
