// Serverpod integration example.
// Add to your pubspec.yaml:
//   dependencies:
//     argos_sdk: ^1.0.0
//     serverpod: ^2.0.0

import 'dart:io';

import 'package:argos_sdk/argos_sdk.dart';

// import 'package:serverpod/serverpod.dart';

void main() async {
  final client = ArgosClient(ArgosConfig(
    apiKey: Platform.environment['ARGOS_API_KEY'] ?? 'your-api-key',
    autoBlockOnBlock: true,
  ));

  // With Serverpod — guard each endpoint method:
  //
  // class TodoEndpoint extends Endpoint {
  //   final ArgosClient _argos = client;
  //
  //   Future<List<Todo>> getTodos(Session session) async {
  //     await argosCheckSession(_argos, session, mode: MiddlewareMode.sync);
  //     return Todo.db.find(session);
  //   }
  //
  //   Future<Todo> createTodo(Session session, String text) async {
  //     return argosGuard(_argos, session, () async {
  //       final todo = Todo(text: text, completed: false);
  //       await Todo.db.insertRow(session, todo);
  //       return todo;
  //     }, mode: MiddlewareMode.sync);
  //   }
  // }
  //
  // On BLOCK verdict, both functions throw ArgosBlockedException —
  // Serverpod will surface this as an error to the calling client.

  // ignore: avoid_print
  print('Serverpod example — add serverpod: ^2.0.0 to your pubspec.yaml to run.');
  client.close();
}
