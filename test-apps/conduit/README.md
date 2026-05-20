# Conduit — `ApplicationChannel` wiring

Conduit (formerly Aqueduct) has a heavyweight project structure (`channel.dart`,
`config.yaml`, ORM scaffolding). The wiring goes into your
`ApplicationChannel.entryPoint`:

```dart
import 'package:conduit/conduit.dart';
import 'package:argos_sdk/argos_sdk.dart';

class MyChannel extends ApplicationChannel {
  late ArgosConduitMiddleware argos;

  @override
  Future prepare() async {
    final client = ArgosClient(ArgosConfig(
      apiKey: options!.context['argosApiKey'] as String,
    ));
    argos = ArgosConduitMiddleware(client, mode: MiddlewareMode.sync);
  }

  @override
  Controller get entryPoint {
    final router = Router();
    router.route('/api/todos/[:id]').link(() => TodoController(argos));
    return router;
  }
}

class TodoController extends ResourceController {
  final ArgosConduitMiddleware argos;
  TodoController(this.argos);

  @Operation.get()
  Future<Response> getTodos(Request request) async {
    final block = await argos.process(request);
    if (block != null) {
      return Response(block['statusCode'] as int, block['headers'] as Map, block['body']);
    }
    return Response.ok({'todos': []});
  }
}
```

## To smoke-test against a real Conduit app

```bash
dart pub global activate conduit
conduit create my-app
cd my-app
# add `argos_sdk` to pubspec.yaml
# replace the channel.dart entryPoint with the snippet above
conduit serve
```
