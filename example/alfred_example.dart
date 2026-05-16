// Alfred integration example.
// Add to your pubspec.yaml:
//   dependencies:
//     argos_sdk: ^1.0.0
//     alfred: ^2.0.0

import 'dart:io';

import 'package:argos_sdk/argos_sdk.dart';

// import 'package:alfred/alfred.dart';

void main() async {
  final config = ArgosConfig(
    apiKey: Platform.environment['ARGOS_API_KEY'] ?? 'your-api-key',
    autoBlockOnBlock: true,
  );
  final client = ArgosClient(config);

  // With Alfred:
  //
  // final app = Alfred();
  //
  // // Apply Argos middleware globally (before all routes)
  // app.all('*', createAlfredMiddleware(client, mode: MiddlewareMode.sync));
  //
  // app.get('/api/todos', (req, res) async {
  //   return {'todos': []};
  // });
  //
  // app.post('/api/todos', (req, res) async {
  //   final body = await req.bodyAsJsonMap;
  //   return {'id': 1, 'text': body['text'], 'completed': false};
  // });
  //
  // await app.listen(8080);
  // print('Alfred server listening on port 8080');

  print('Alfred example — add alfred: ^2.0.0 to your pubspec.yaml to run.');
  client.close();
}
