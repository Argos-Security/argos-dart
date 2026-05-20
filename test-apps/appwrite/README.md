# Appwrite Cloud Functions (Dart runtime) — handler wrapper

Appwrite Functions doesn't have a middleware system — the SDK wraps your
function handler instead:

```dart
import 'dart:io';
import 'package:argos_sdk/argos_sdk.dart';

final _argos = ArgosClient(ArgosConfig(
  apiKey: Platform.environment['ARGOS_API_KEY']!,
));

Future start(final req, final res) =>
    wrapAppwriteHandler(_argos, _handler)(req, res);

Future _handler(dynamic req, dynamic res) async {
  // Your function logic here.
  return res.json({'result': 'success'});
}
```

The `req` and `res` objects are dynamic because they're injected by the
Appwrite Dart runtime at runtime — there's no compile-time type to import
without the Appwrite runtime in your build.

## To smoke-test against a real Appwrite deployment

```bash
appwrite init function
# choose Dart 3.x runtime
cd functions/my-fn
# add argos_sdk to pubspec.yaml
# replace lib/main.dart with the snippet above
appwrite deploy function
appwrite functions create-execution --functionId my-fn
```
