// Dart Frog integration example.
// In a real Dart Frog project this lives at routes/_middleware.dart
//
// Add to your pubspec.yaml:
//   dependencies:
//     argos_sdk: ^1.0.0
//     dart_frog: ^1.0.0

// In routes/_middleware.dart:
//
// import 'package:dart_frog/dart_frog.dart';
// import 'package:argos_sdk/argos_sdk.dart';
//
// final _argos = ArgosClient(
//   ArgosConfig(apiKey: Platform.environment['ARGOS_API_KEY']!),
// );
//
// Handler middleware(Handler handler) =>
//     handler.use(createArgosShelfMiddleware(_argos, mode: MiddlewareMode.sync));

void main() {
  // ignore: avoid_print
  print('See the comment above for Dart Frog integration instructions.');
}
