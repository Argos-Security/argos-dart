// Conduit (formerly Aqueduct) integration example.
// Add to your pubspec.yaml:
//   dependencies:
//     argos_sdk: ^1.0.0
//     conduit: ^4.0.0

import 'dart:io';

import 'package:argos_sdk/argos_sdk.dart';

// import 'package:conduit/conduit.dart';

void main() async {
  final config = ArgosConfig(
    apiKey: Platform.environment['ARGOS_API_KEY'] ?? 'your-api-key',
    autoBlockOnBlock: true,
  );
  final client = ArgosClient(config);

  // With Conduit — in your ApplicationChannel:
  //
  // class MyChannel extends ApplicationChannel {
  //   late ArgosConduitMiddleware _argosMiddleware;
  //
  //   @override
  //   Future prepare() async {
  //     _argosMiddleware = ArgosConduitMiddleware(
  //       ArgosClient(ArgosConfig(apiKey: options!.context['argosApiKey']!)),
  //       mode: MiddlewareMode.sync,
  //     );
  //   }
  //
  //   @override
  //   Controller get entryPoint {
  //     final router = Router();
  //     router.route('/api/todos/[:id]').link(() => TodoController(_argosMiddleware));
  //     return router;
  //   }
  // }
  //
  // class TodoController extends ResourceController {
  //   final ArgosConduitMiddleware argos;
  //   TodoController(this.argos);
  //
  //   @Operation.get()
  //   Future<Response> getTodos(Request request) async {
  //     final block = await argos.process(request);
  //     if (block != null) {
  //       return Response(block['statusCode'] as int, block['headers'] as Map, block['body']);
  //     }
  //     return Response.ok({'todos': []});
  //   }
  // }

  print('Conduit example — add conduit: ^4.0.0 to your pubspec.yaml to run.');
  client.close();
}
