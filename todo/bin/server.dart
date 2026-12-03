import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:argos_sdk/argos_sdk.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

// ── Argos configuration ─────────────────────────────────────────────────────

final _apiKey = Platform.environment['ARGOS_API_KEY'] ?? 'demo-key';

int _envInt(String name, int fallback) =>
    int.tryParse(Platform.environment[name] ?? '') ?? fallback;

final _argos = ArgosClient(ArgosConfig(
  apiKey: _apiKey,
  baseUrl: Platform.environment['ARGOS_BASE_URL'] ??
      'https://api.argossecops.com',
  autoBlockOnBlock: true,
  // The middleware awaits the blocklist check on every request, so an
  // unreachable gateway must fail open in about a second instead of holding
  // requests for the SDK default of 30 s x 3 retries (per lookup).
  timeout: Duration(milliseconds: _envInt('ARGOS_TIMEOUT_MS', 2000)),
  maxRetries: _envInt('ARGOS_MAX_RETRIES', 0),
));

// ── In-memory storage ───────────────────────────────────────────────────────

final List<Map<String, dynamic>> _todos = [
  {'id': 1, 'text': 'Learn Dart', 'completed': false},
  {'id': 2, 'text': 'Integrate Argos Security', 'completed': true},
];
int _nextId = 3;

// ── Handlers ────────────────────────────────────────────────────────────────

Response _jsonResponse(Object? body, [int status = 200]) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
    );

Future<Response> _listTodos(Request request) async => _jsonResponse(_todos);

Future<Response> _createTodo(Request request) async {
  final raw = await request.readAsString();
  Map<String, dynamic> body;
  try {
    body = jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return _jsonResponse({'error': 'invalid_json'}, 400);
  }

  final todo = {
    'id': _nextId++,
    'text': body['text'] ?? '',
    'completed': false,
  };
  _todos.add(todo);
  return _jsonResponse(todo);
}

Future<Response> _updateTodo(Request request, String id) async {
  final intId = int.tryParse(id);
  if (intId == null) return _jsonResponse({'error': 'bad_id'}, 400);

  final raw = await request.readAsString();
  Map<String, dynamic> body;
  try {
    body = jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return _jsonResponse({'error': 'invalid_json'}, 400);
  }

  final todo = _todos.firstWhere(
    (t) => t['id'] == intId,
    orElse: () => <String, dynamic>{},
  );
  if (todo.isEmpty) return _jsonResponse({'error': 'not_found'}, 404);

  if (body.containsKey('completed')) {
    todo['completed'] = body['completed'];
  }
  return _jsonResponse(todo);
}

Future<Response> _deleteTodo(Request request, String id) async {
  final intId = int.tryParse(id);
  if (intId == null) return _jsonResponse({'error': 'bad_id'}, 400);
  _todos.removeWhere((t) => t['id'] == intId);
  return _jsonResponse({'success': true});
}

// ── Argos admin helpers (dev only) ──────────────────────────────────────────

Future<Response> _listBlocklist(Request request) async {
  final entries = await _argos.listBlocklist();
  return _jsonResponse(entries.map((e) => e.toJson()).toList());
}

Future<Response> _unblockOne(Request request, String entryId) async {
  try {
    await _argos.unblock(entryId);
    return _jsonResponse({'success': true, 'unblocked': entryId});
  } catch (e) {
    return _jsonResponse({'error': e.toString()}, 500);
  }
}

Future<Response> _specStatus(Request request) async {
  final sv = _argos.specValidator;
  return _jsonResponse({
    'loaded': sv.isLoaded,
    'last_fetch': sv.lastFetch?.toUtc().toIso8601String(),
    'ttl_seconds': sv.ttl.inSeconds,
    'path_count': sv.pathCount,
  });
}

Future<Response> _specValidateAdmin(Request request) async {
  Map<String, dynamic> body;
  try {
    body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
  } catch (_) {
    return _jsonResponse({'error': 'invalid_json'}, 400);
  }
  final method = (body['method'] ?? 'GET') as String;
  final path = (body['path'] ?? '/') as String;
  final bodyStr = body['body'] as String?;
  final result = await _argos.specValidator.validate(
    method: method,
    path: path,
    body: bodyStr,
  );
  return _jsonResponse(result?.toJson() ?? {'skipped': true, 'reason': 'spec not loaded'});
}

Future<Response> _unblockAll(Request request) async {
  final entries = await _argos.listBlocklist();

  final unblocked = <String>[];
  for (final entry in entries) {
    final id = entry.id;
    if (id == null) continue;
    try {
      await _argos.unblock(id);
      unblocked.add(id);
    } catch (_) {}
  }
  return _jsonResponse({'success': true, 'unblocked_count': unblocked.length, 'ids': unblocked});
}

// ── Server entrypoint ───────────────────────────────────────────────────────

void main() async {
  final router = Router()
    ..get('/api/todos', _listTodos)
    ..post('/api/todos', _createTodo)
    ..patch('/api/todos/<id>', _updateTodo)
    ..delete('/api/todos/<id>', _deleteTodo)
    ..get('/api/argos/blocklist', _listBlocklist)
    ..delete('/api/argos/blocklist', _unblockAll)
    ..delete('/api/argos/blocklist/<id>', _unblockOne)
    ..get('/api/argos/spec-status', _specStatus)
    ..post('/api/argos/validate', _specValidateAdmin);

  final staticHandler = createStaticHandler(
    'public/static',
    defaultDocument: 'index.html',
  );

  // Cascade: try API routes first; if no match, serve static files.
  final cascade = Cascade()
      .add((Request req) async {
        final res = await router.call(req);
        if (res.statusCode == 404) return Response.notFound('no api route');
        return res;
      })
      .add(staticHandler);

  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(createShelfMiddleware(
        _argos,
        mode: MiddlewareMode.sync,
        includeBody: true,
      ))
      .addHandler(cascade.handler);

  final port = int.tryParse(Platform.environment['PORT'] ?? '8080') ?? 8080;
  final server = await io.serve(handler, '0.0.0.0', port);

  // ignore: avoid_print
  print('🛡️  Argos-protected Todo server on http://localhost:${server.port}');
  // ignore: avoid_print
  print('   API key: ${_apiKey.length > 12 ? '${_apiKey.substring(0, 12)}…' : _apiKey}');

  ProcessSignal.sigint.watch().listen((_) async {
    // ignore: avoid_print
    print('\nShutting down…');
    _argos.close();
    await server.close();
    exit(0);
  });
}
