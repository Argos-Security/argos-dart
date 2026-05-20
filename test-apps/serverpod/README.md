# Serverpod — per-endpoint session guard

Serverpod uses an RPC-based architecture, not HTTP middleware. The Argos SDK
provides `argosCheckSession()` and `argosGuard()` helpers that you call at
the top of each `Endpoint` method:

```dart
import 'package:serverpod/serverpod.dart';
import 'package:argos_sdk/argos_sdk.dart';

final _argos = ArgosClient(ArgosConfig(
  apiKey: const String.fromEnvironment('ARGOS_API_KEY'),
));

class TodoEndpoint extends Endpoint {
  Future<List<Todo>> getTodos(Session session) async {
    await argosCheckSession(_argos, session, mode: MiddlewareMode.sync);
    return Todo.db.find(session);
  }

  Future<Todo> createTodo(Session session, String text) async {
    return argosGuard(_argos, session, () async {
      final todo = Todo(text: text, completed: false);
      await Todo.db.insertRow(session, todo);
      return todo;
    }, mode: MiddlewareMode.sync);
  }
}
```

On `BLOCK` verdict, both helpers throw `ArgosBlockedException`, which
Serverpod surfaces as a typed error to the calling client.

## To smoke-test against a real Serverpod project

```bash
dart pub global activate serverpod_cli
serverpod create my-app
cd my-app/server
# add `argos_sdk` to pubspec.yaml
# add the snippet above to lib/src/endpoints/todo_endpoint.dart
dart bin/main.dart
```
