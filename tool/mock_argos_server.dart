// Local, dependency-free stand-in for the Argos gateway.
//
// It exists so the demo and the README quick start can be reproduced without a
// real API key or network access. It implements only the handful of endpoints
// the SDK calls and uses a deliberately simple rule: any ingest body containing
// `<script` or `DROP TABLE` is a BLOCK, everything else is ALLOW.
//
// Run:
//   dart run tool/mock_argos_server.dart --port 9099
//
// Then point a host app at it:
//   ARGOS_BASE_URL=http://127.0.0.1:9099 PORT=8080 dart run todo/bin/server.dart
//
// This is a demo fixture, not a security product. It does not model the real
// ML scoring engine.

import 'dart:convert';
import 'dart:io';

const _envId = '00000000-0000-0000-0000-000000000000';

final _blockedIps = <String>{};
var _seq = 0;

Future<void> main(List<String> args) async {
  var port = 9099;
  for (var i = 0; i < args.length - 1; i++) {
    if (args[i] == '--port') port = int.parse(args[i + 1]);
  }

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('mock Argos gateway on http://127.0.0.1:${server.port}');

  await for (final req in server) {
    final label = '${req.method} ${req.uri.path}';
    try {
      await _handle(req);
      stdout.writeln('$label -> ${req.response.statusCode}');
    } catch (e) {
      req.response.statusCode = 500;
      req.response.write(jsonEncode({'error': e.toString()}));
      await req.response.close();
      stdout.writeln('$label -> 500 ($e)');
    }
  }
}

Future<void> _handle(HttpRequest req) async {
  final path = req.uri.path;
  final body = await utf8.decoder.bind(req).join();

  if (req.method == 'GET' && path == '/api/v1/me') {
    return _json(req, 200, {'environment_id': _envId});
  }

  if (req.method == 'GET' && path == '/api/v1/spec') {
    return _json(req, 200, {
      'spec': {
        'openapi': '3.0.0',
        'paths': {
          '/api/todos': {
            'get': {
              'responses': {'200': {'description': 'ok'}}
            },
            'post': {
              'responses': {'200': {'description': 'ok'}}
            }
          }
        }
      }
    });
  }

  if (req.method == 'POST' && path == '/api/v1/ingest') {
    final malicious = body.contains('<script') ||
        body.toLowerCase().contains('drop table');
    _seq++;
    if (malicious) {
      return _json(req, 403, {
        'id': 'evt_$_seq',
        'signal': 'BLOCK',
        'decision': {'verdict': 'BLOCK', 'reason': 'xss detected (mock)'},
      });
    }
    return _json(req, 200, {'id': 'evt_$_seq', 'signal': 'ALLOW'});
  }

  if (req.method == 'GET' && path == '/api/v1/admin/blocklist/ip/check') {
    final ip = req.uri.queryParameters['ip'] ?? '';
    final blocked = _blockedIps.contains(ip);
    return _json(req, 200, {
      'blocked': blocked,
      if (blocked) 'reason': 'auto-blocked by demo',
    });
  }

  if (req.method == 'POST' && path == '/api/v1/admin/blocklist') {
    final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
    if (decoded is Map && decoded['type'] == 'ip') {
      _blockedIps.add(decoded['value'].toString());
    }
    _seq++;
    return _json(req, 200, {'id': 'blk_$_seq'});
  }

  if (req.method == 'GET' && path == '/api/v1/admin/blocklist') {
    return _json(req, 200, {
      'items': _blockedIps
          .map((ip) => {
                'id': 'blk_$ip',
                'type': 'ip',
                'value': ip,
                'reason': 'auto-blocked by demo',
              })
          .toList(),
    });
  }

  if (req.method == 'DELETE' && path.startsWith('/api/v1/admin/blocklist/')) {
    final id = path.split('/').last;
    if (id.startsWith('blk_')) _blockedIps.remove(id.substring(4));
    return _json(req, 200, {'ok': true});
  }

  return _json(req, 404, {'error': 'not found', 'path': path});
}

Future<void> _json(HttpRequest req, int status, Object body) async {
  req.response.statusCode = status;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  await req.response.close();
}
