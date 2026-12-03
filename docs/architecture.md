# Architecture

`argos_sdk` follows a hexagonal (ports and adapters) layout.

```
lib/
  src/
    domain/        pure types and logic: config, event/verdict models,
                   blocklist cache, circuit breaker, retry, validation,
                   event normalisation and payload building
    ports/         interfaces: ArgosTransport, SpecSource, Clock,
                   Diagnostics, IArgosClient
    application/   use cases: ingest, batch, block, check access, health,
                   environment detection, event queue; plus services
                   (response interpreter, OpenAPI validation)
    adapters/      concrete outbound adapters (package:http transport,
                   OpenAPI spec source)
    composition/   ArgosClient — wires the graph, exposes the facade
    middleware/    framework driving adapters (Shelf, Dart Frog, Conduit,
                   Alfred, Serverpod, Appwrite, Firebase)
```

## Request flow (Shelf, sync mode)

1. `createShelfMiddleware` checks `excludePaths`.
2. It extracts the client IP (`X-Forwarded-For`, `X-Real-IP`, peer) and user
   ID (identity header, default `x-user-id`).
3. If `checkBlocklist` is on, `client.checkAccess` reads the TTL cache; a hit
   returns `403` immediately without touching the network.
4. The request body is read and buffered, then re-attached to the downstream
   request so handlers can read it.
5. `buildPacket` produces a v2 payload
   (`event.type/method/path/timestamp`, `actor.ip/user_id/ua`, `data`).
6. `IngestEventUseCase` normalises metadata, validates it, normalises the
   payload, attaches `sdk_validation` when a spec is loaded, and POSTs
   `{payload, metadata}` to `/api/v1/ingest`.
7. A `BLOCK` verdict (HTTP 403) becomes `403` with `x-argos-verdict: BLOCK`
   and `x-argos-reason`. `autoBlockOnBlock` puts the IP in the local cache and
   posts it to the dashboard blocklist.
8. `ALLOW` continues to the handler, adding `x-argos-verdict`.

Failures (timeouts, 5xx, bad JSON) are swallowed by the middleware — it fails
open, so Argos cannot take the host app down.

## The ingestion contract

The real service (evidence in `/home/sifr/Workspaces/argos/CONTRACT.md`) binds
`{payload, metadata}`, requires `X-API-Key` and `X-Environment-ID`, and parses:

```
payload.event.type      required
payload.event.method    required
payload.event.path      required
payload.actor.ip        required
```

The response is `{verdict, anomaly_score, event_id, reason}`, with HTTP 403
when `verdict == BLOCK`.

`EventNormalizer.normalizePayload` is the single place that enforces this. It
accepts either the strict v2 shape or a flat convenience map
(`event_type`, `user_id`, `ip`, `body`, ...), applies defaults for method/path/
ip, and throws `ArgosValidationError` naming the missing field when it cannot
produce a valid event.

## Async queue

`EventQueueUseCase` holds a `Queue` (O(1) eviction at `maxSize`), flushes on a
timer, sends one event via `/ingest` or many via `/ingest/batch`. It is
in-process and bounded; it is not durable.
