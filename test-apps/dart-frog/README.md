# Dart Frog — `routes/_middleware.dart` wiring

Dart Frog requires the `dart_frog` CLI to scaffold a project. The middleware
file you'd add at `routes/_middleware.dart`:

```dart
import 'dart:io';
import 'package:dart_frog/dart_frog.dart';
import 'package:argos_sdk/argos_sdk.dart';

final _argos = ArgosClient(
  ArgosConfig(apiKey: Platform.environment['ARGOS_API_KEY']!),
);

Handler middleware(Handler handler) =>
    handler.use(createArgosShelfMiddleware(_argos, mode: MiddlewareMode.sync));
```

The Argos SDK exposes `createArgosShelfMiddleware` because Dart Frog is built
on Shelf, so the Shelf middleware works directly.

## To smoke-test against a real Dart Frog project

```bash
dart pub global activate dart_frog_cli
dart_frog create my-app
cd my-app
# add `argos_sdk` to pubspec.yaml (path: /path/to/sdk/argos-dart)
# copy the middleware snippet above to routes/_middleware.dart
dart_frog dev
```
