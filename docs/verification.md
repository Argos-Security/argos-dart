# Verification

Run everything locally:

```bash
dart pub get
dart analyze                 # static analysis, warnings are errors in CI
dart test                    # 88 tests
dart run benchmark/sdk_benchmark.dart
```

CI (`.github/workflows/ci.yml`) runs `dart analyze` and `dart test` on Dart
3.5, 3.6, 3.7 and stable; analyses the `todo` demo package separately;
validates package metadata with `dart pub publish --dry-run` (which never
publishes); and boots the demo for a smoke test.

The `Integration · Shelf demo` job runs `tool/ci_shelf_smoke.sh`, which starts
`tool/mock_argos_server.dart` and points the demo at it with `ARGOS_BASE_URL`.
The job needs no network egress and no secret, and asserts all three routes
plus a live `403 BLOCK` on `<script>`. Pointing the demo at the public gateway
instead is what made the first real run fail: the per-request blocklist lookup
waited out the SDK retry budget and exceeded `smoke.sh`'s 5 s curl deadline, so
`/` was reported as `000` while later requests (circuit open) passed.

## Test inventory

| File | What it proves |
|---|---|
| `test/client_test.dart` | ingest ALLOW/BLOCK, fail-open, auth error, circuit open, blocklist cache, auto-block, `BlocklistEntry.toJson` |
| `test/contract_test.dart` | strict-mock contract: headers, flat→v2 normalisation, structured pass-through, `verdict:BLOCK` surfacing, client-side rejection naming `event.type`/`actor.ip` |
| `test/core/blocklist_cache_test.dart` | TTL hit/miss/expiry/invalidate/clear |
| `test/core/circuit_breaker_test.dart` | open after threshold, reset, half-open after timeout |
| `test/core/retry_calculator_test.dart` | none/linear/exponential delays, cap, jitter bounds |
| `test/core/transport_retry_test.dart` | 5xx retried, retries exhausted, 404 not retried |
| `test/core/event_queue_test.dart` | enqueue without flush, bounded eviction, single vs batch flush |
| `test/middleware_shelf_test.dart` | Shelf allow/block, headers, excluded paths, fail-open, body forwarding, async mode |
| `test/middleware_integrations_test.dart` | Dart Frog, Firebase, Appwrite, Serverpod, Conduit and Alfred (real loopback `HttpServer`) |
| `test/utils/metadata_validator_test.dart` | metadata field/length/IP/UUID checks |
| `test/validation/spec_validator_test.dart` | OpenAPI fetch/cache and violation taxonomy |

## Strict contract mock

`test/contract_test.dart` uses a `MockClient` that does not accept anything:

- rejects a missing `X-API-Key`, missing `X-Environment-ID`, or any
  `Authorization` header;
- parses the body and returns `400` naming the first missing v2 field;
- returns `403 {"verdict":"BLOCK","reason":"xss detected"}` for a malicious
  body.

This is the mock that would have caught the original flat-payload defect.

## What is not verified here

- The real Argos service (needs an API key and network). The strict mock is
  modelled on `CONTRACT.md`, not a live contract test.
- The six non-Shelf framework packages are not installed in this repo; the
  adapters are tested against fakes that implement the surface they use, plus
  a real `dart:io` loopback server for Alfred.
- `Firebase Functions` is marked experimental upstream.
