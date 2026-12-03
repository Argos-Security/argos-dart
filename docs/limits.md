# Limits

Be explicit about what this SDK does and does not do.

## Detection

- Detection, scoring and verdicts happen in the Argos service. The SDK does
  not run ML models or signature matching locally.
- A block is only as good as the verdict the service returns. If the service
  is unreachable, the middleware fails open and the request proceeds.
- `autoBlockOnBlock` trusts the `BLOCK` verdict; a false positive can block a
  legitimate IP until the blocklist entry or cache TTL expires.

## Contract

- The ingestion service requires `X-Environment-ID`. The SDK can auto-detect
  it from `GET /api/v1/me` asynchronously, but a request issued before
  detection completes omits the header and will be rejected by the real
  service. Set `ArgosConfig.environmentId` explicitly for guaranteed
  compliance.
- `payload` must be v2. Flat events are normalised; a flat event with no
  `event_type`/`type` is rejected locally. Malformed structured events are
  rejected with `ArgosValidationError` naming the field.
- The response contract is `verdict`/`reason`; legacy `signal` is still
  accepted for compatibility.

## Middleware and transport

- `MiddlewareMode.async_` does not block the current request. A malicious
  request passes through once; later requests from the same IP may be blocked
  via the cached blocklist.
- The async queue is in-process, bounded (`queueSize`) and not durable. A
  process crash loses queued events.
- The circuit breaker fails open after the configured number of failures.
  While open, `ingest` throws `ArgosCircuitOpenError` and middleware fails
  open.
- The SDK does not retry 4xx responses; 5xx responses are retried up to
  `maxRetries` with exponential backoff and jitter.
- Bodies are buffered in memory for inspection, up to what the host framework
  allows. There is no streaming inspection.

## Framework coverage

- Shelf has an end-to-end test and a runnable demo.
- Dart Frog, Conduit, Alfred, Serverpod, Appwrite and Firebase adapters are
  tested against fakes; the corresponding framework packages are not part of
  this package's dependency graph.
- Firebase Functions support is experimental because the upstream Dart
  Functions runtime is beta.

## Packaging

- The package is intended for git/path use as documented; publishing is a
  deliberate, tag-only release action.
- `todo/` and `test-apps/` are excluded from root analysis and from the
  published package; they are separate packages.
