import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

import 'package:argos_sdk/argos_sdk.dart';

void main() async {
  final config = ArgosConfig(
    apiKey: Platform.environment['ARGOS_API_KEY'] ?? 'your-api-key',
    autoBlockOnBlock: true,
  );
  final client = ArgosClient(config);

  final handler = Pipeline()
      .addMiddleware(createShelfMiddleware(client, mode: MiddlewareMode.sync))
      .addHandler(_router);

  final server = await io.serve(handler, 'localhost', 8080);
  print('Argos-protected Shelf server on http://localhost:${server.port}');
}

Response _router(Request request) {
  if (request.url.path == 'api/todos') {
    return Response.ok(
      '{"todos":[]}',
      headers: {'content-type': 'application/json'},
    );
  }
  return Response.notFound('Not Found');
}
