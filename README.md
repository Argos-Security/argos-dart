# Argos Security SDK for Dart

[![CI](https://github.com/Argos-Security/argos-dart/actions/workflows/ci.yml/badge.svg)](https://github.com/Argos-Security/argos-dart/actions/workflows/ci.yml)

HTTP monitoring and threat-detection middleware for Dart backend frameworks.
Every request is sent to the Argos ingestion API for analysis; a `BLOCK`
verdict is returned to the caller as `403` before the request reaches your
handler, and the offending IP can be cached/auto-blocked locally.

Supports **Shelf · Dart Frog · Conduit · Alfred · Serverpod · Appwrite
Functions · Firebase Functions** (the last one is experimental because Dart
Firebase Functions are still beta).

> Supabase Edge Functions run on Deno, not Dart; use the TypeScript SDK.

---

## Install

```bash
dart pub add argos_sdk
```

Or add it to `pubspec.yaml`:

```yaml
dependencies:
  argos_sdk: ^1.0.0
```

Add the framework package you use (`shelf`, `dart_frog`, `conduit`, `alfred`,
`serverpod`). All framework integrations are optional.

Requires Dart `>=3.0.0 <4.0.0`.

---

## Quick start

```dart
import 'dart:io';

import 'package:argos_sdk/argos_sdk.dart';

Future<void> main() async {
  final client = ArgosClient(ArgosConfig(
    apiKey: Platform.environment['ARGOS_API_KEY']!,
    // Required by the ingestion service (X-Environment-ID). Auto-detection is
    // best-effort, so set it explicitly in production.
    environmentId: Platform.environment['ARGOS_ENVIRONMENT_ID']!,
  ));

  final event = await client.ingest({
    'event_type': 'login',
    'user_id': 'user123',
    'ip': '203.0.113.7',
  });

  if (event.isBlocked) {
    print('blocked: ${event.blockReason}');
  } else {
    print('verdict: ${event.verdict}');
  }

  client.close();
}
```

`ingest` also accepts the strict v2 shape directly:

```dart
await client.ingest({
  'schema_version': 2,
  'event': {'type': 'login', 'method': 'POST', 'path': '/login'},
  'actor': {'ip': '203.0.113.7', 'user_id': 'user123'},
  'data': {'body': '{"user":"user123"}'},
});
```

A flat event without any event type is rejected before the HTTP call with an
`ArgosValidationError` naming `event.type`; a structured event missing a
required field names that field (for example `event.method` or `actor.ip`).

### Shelf middleware

```dart
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:argos_sdk/argos_sdk.dart';

void main() async {
  final client = ArgosClient(ArgosConfig(
    apiKey: Platform.environment['ARGOS_API_KEY']!,
    environmentId: Platform.environment['ARGOS_ENVIRONMENT_ID']!,
    autoBlockOnBlock: true,
  ));

  final handler = const Pipeline()
      .addMiddleware(createShelfMiddleware(client, mode: MiddlewareMode.sync))
      .addHandler((req) => Response.ok('hello'));

  await io.serve(handler, 'localhost', 8080);
}
```

### Verified local run

The repository ships `tool/mock_argos_server.dart`, a tiny stand-in for the
gateway that enforces the same v2 fields and returns `403 {verdict: BLOCK}` for
`<script>`/`DROP TABLE`. With the demo pointed at it:

```bash
dart run tool/mock_argos_server.dart --port 9099 &
ARGOS_BASE_URL=http://127.0.0.1:9099 PORT=8080 dart run todo/bin/server.dart &
```

Actual output (`curl` against the demo):

```text
$ curl -s -i -X POST localhost:8080/api/todos -H 'content-type: application/json' \
    -d '{"text":"Buy milk"}'
HTTP/1.1 200 OK
x-argos-verdict: ALLOW
{"id":3,"text":"Buy milk","completed":false}

$ curl -s -i -X POST localhost:8080/api/todos -H 'content-type: application/json' \
    -H 'x-forwarded-for: 198.51.100.7' -d '{"text":"<script>alert(1)</script>"}'
HTTP/1.1 403 Forbidden
x-argos-verdict: BLOCK
x-argos-reason: xss detected (mock)
{"error":"blocked","reason":"xss detected (mock)"}
```

A second request from `198.51.100.7` is rejected at the blocklist fast path
with `x-argos-reason: Auto-blocked: BLOCK verdict`.

---

## Capabilities and proof

| Capability | Implementation | Proving test |
|---|---|---|
| Ingest returns normalised `ALLOW`/`BLOCK` verdict | `src/application/use_cases/ingest_event_use_case.dart`, `models/event.dart` | `test/client_test.dart` → "returns event on ALLOW signal", "returns BLOCK event on 403 from /ingest" |
| Real contract headers (`X-API-Key`, `X-Environment-ID`, no `Authorization`) | `adapters/http/http_argos_transport.dart` | `test/contract_test.dart` → "sends X-API-Key and X-Environment-ID, never Authorization" |
| Flat event normalised to v2 (`event.type/method/path`, `actor.ip`) | `domain/events/event_normalizer.dart` | `test/contract_test.dart` → "wraps event_type into the v2 event/actor/data shape" |
| Invalid event rejected client-side with field name | `event_normalizer.dart` | `test/contract_test.dart` → three "client-side rejection" tests |
| BLOCK 403 surfaced as a block with reason | `response_interpreter.dart`, `models/event.dart` | `test/contract_test.dart` → "surfaces a top-level verdict:BLOCK 403 as a block" |
| Shelf middleware blocks before the handler | `middleware/shelf_middleware.dart` | `test/middleware_shelf_test.dart` → "blocks request with 403 on BLOCK verdict" |
| Dart Frog, Firebase, Appwrite, Serverpod, Conduit, Alfred adapters | `middleware/*_middleware.dart` | `test/middleware_integrations_test.dart` (Alfred via loopback `HttpServer`) |
| Fail-open on transport/API errors | middleware `catch` + interpreter | `test/middleware_shelf_test.dart` → "fails open on Argos error (500)" |
| Auto-block on BLOCK verdict | `ingest_event_use_case.dart` | `test/client_test.dart` → "caches the offending IP so the next check needs no HTTP" |
| TTL blocklist cache | `domain/caching/blocklist_cache.dart` | `test/core/blocklist_cache_test.dart` |
| Circuit breaker | `domain/resilience/circuit_breaker.dart` | `test/core/circuit_breaker_test.dart` |
| Retry strategy + transport retry | `retry_calculator.dart`, `http_argos_transport.dart` | `test/core/retry_calculator_test.dart`, `test/core/transport_retry_test.dart` |
| Async event queue | `use_cases/event_queue_use_case.dart` | `test/core/event_queue_test.dart` |
| OpenAPI request validation | `services/spec_validation_service.dart` | `test/validation/spec_validator_test.dart` |
| Metadata validation | `domain/validation/metadata_validator.dart` | `test/utils/metadata_validator_test.dart` |

88 tests, run with `dart test`.

---

## Modes

| Mode | Behaviour |
|---|---|
| `MiddlewareMode.sync` | Waits for the verdict, blocks inline. Use for security-critical endpoints. |
| `MiddlewareMode.async_` | Enqueues the event and responds immediately; blocking only happens on a later request via the cached blocklist. |

## Configuration

```dart
ArgosConfig(
  apiKey: 'argus_env_...',
  environmentId: '00000000-0000-0000-0000-000000000000',
  baseUrl: 'https://api.argossecops.com',
  autoBlockOnBlock: true,
  timeout: Duration(seconds: 30),
  maxRetries: 3,
  circuitBreakerThreshold: 5,
  circuitBreakerTimeout: Duration(seconds: 60),
  queueSize: 1000,
  flushInterval: Duration(seconds: 5),
  blocklistCacheTtl: Duration(seconds: 60),
  retryStrategy: RetryStrategy.exponential,
)
```

---

## Limits

See [docs/limits.md](docs/limits.md). The important ones:

- Detection happens in the Argos service; this SDK does not run ML locally.
- If `environmentId` is unset and auto-detection has not completed,
  `X-Environment-ID` is omitted and the real service rejects the request.
  Set `environmentId` explicitly for guaranteed compliance.
- `MiddlewareMode.async_` does not block the current request.
- The async queue is in-process and bounded; a crash loses queued events.
- Framework adapters are tested against fakes (and a real loopback server for
  Alfred); the SDK does not depend on those framework packages.

---

## Development

```bash
dart pub get
dart analyze
dart test
dart run benchmark/sdk_benchmark.dart
```

See [docs/architecture.md](docs/architecture.md),
[docs/verification.md](docs/verification.md) and
[docs/benchmarks.md](docs/benchmarks.md).

## License

MIT. See [LICENSE](LICENSE). Copyright (C) 2026 Argos-Security <contact@argossecops.com>.
