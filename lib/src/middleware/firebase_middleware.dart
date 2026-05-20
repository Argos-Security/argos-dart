// Firebase Cloud Functions (Dart) integration — EXPERIMENTAL.
// Requires: firebase_functions: ^0.1.0 in your pubspec.yaml (experimental, May 2026).
//
// Firebase Dart Functions use Shelf Request/Response types internally.
// Use createShelfMiddleware directly, or use the convenience wrapper below.
//
// Usage:
//   import 'package:firebase_functions/firebase_functions.dart';
//   import 'package:argos_sdk/argos_sdk.dart';
//
//   void main(List<String> args) {
//     runFunctions((firebase) {
//       firebase.https.onRequest(
//         name: 'myFunction',
//         createFirebaseHandler(client, (request) async {
//           return Response.ok('Hello from Dart!');
//         }),
//       );
//     });
//   }

import 'package:shelf/shelf.dart';

import '../composition/argos_client.dart';
import 'shelf_middleware.dart';

export 'shelf_middleware.dart' show MiddlewareMode;

/// Handler type used by Firebase Dart Functions.
typedef FirebaseHandler = Future<Response> Function(Request request);

/// Wraps a Firebase Dart Function handler with Argos security inspection.
///
/// Internally applies [createShelfMiddleware] since Firebase Dart Functions
/// use Shelf [Request]/[Response] types.
FirebaseHandler createFirebaseHandler(
  ArgosClient client,
  FirebaseHandler handler, {
  MiddlewareMode mode = MiddlewareMode.async_,
  bool checkBlocklist = true,
  List<String> excludePaths = const ['/health', '/_health'],
  bool includeBody = true,
  bool includeHeaders = true,
  String identityHeader = 'x-user-id',
}) {
  final middleware = createShelfMiddleware(
    client,
    mode: mode,
    checkBlocklist: checkBlocklist,
    excludePaths: excludePaths,
    includeBody: includeBody,
    includeHeaders: includeHeaders,
    identityHeader: identityHeader,
  );

  final wrappedHandler = middleware(handler);

  return (Request request) async => wrappedHandler(request);
}
