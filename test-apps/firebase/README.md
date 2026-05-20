# Firebase Cloud Functions (Dart) — EXPERIMENTAL

Firebase Cloud Functions for Dart is in **public preview** as of May 2026.
The SDK provides `createFirebaseHandler` as a Shelf-compatible wrapper:

```dart
import 'package:firebase_functions/firebase_functions.dart';
import 'package:argos_sdk/argos_sdk.dart';
import 'package:shelf/shelf.dart';

void main(List<String> args) {
  final argos = ArgosClient(ArgosConfig(
    apiKey: String.fromEnvironment('ARGOS_API_KEY'),
  ));

  runFunctions((firebase) {
    firebase.https.onRequest(
      name: 'hello',
      createFirebaseHandler(argos, (request) async {
        return Response.ok('{"ok":true,"framework":"firebase-fn"}',
            headers: {'content-type': 'application/json'});
      }),
    );
  });
}
```

## To smoke-test

Firebase Dart Functions requires:
1. Firebase CLI with the experimental Dart Functions plugin enabled
2. A Firebase project (`firebase init functions --language=dart`)
3. The Firebase Functions Emulator Suite (`firebase emulators:start`)

None of these are available in this dev container — this folder is reference
documentation only. The runtime contract matches Shelf, so the same wiring
verified in `sdk/test/dart/shelf/` applies once the Firebase tooling is in
place.
