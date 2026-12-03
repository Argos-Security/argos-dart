# Benchmarks

Run:

```bash
dart run benchmark/sdk_benchmark.dart
```

The harness uses an in-memory `ArgosTransport`, so it measures SDK overhead,
not network or model latency. Iterations are listed in the output; each case is
warmed up before timing.

## Recorded run

Environment: Dart 3.14.1 (stable), Linux x86_64.

| Case | ns/op | ops/s |
|---|---:|---:|
| Blocklist cache hit | 78.3 | 12.8 M |
| `buildPacket()` | 2 063 | 0.48 M |
| Bare Shelf handler (baseline) | 7 171 | 0.14 M |
| Middleware sync, ALLOW (in-memory transport) | 32 882 | 30 k |
| Middleware async_ (enqueue) | 14 627 | 68 k |

## Reading the numbers

- A blocklist cache hit is ~78 ns, i.e. far below a millisecond. The TTL cache
  is the cheap path that avoids an HTTP call.
- `buildPacket` allocates a map and parses JSON when the body is JSON; ~2 µs
  dominates the sync middleware's non-network cost.
- With an instantaneous transport, sync is slower than async because sync
  awaits the full ingest pipeline. In production the difference is dominated
  by the network round-trip that async avoids. The benchmark isolates SDK
  overhead only.
- The async queue previously used `List.removeAt(0)`, making enqueue
  O(queueSize) once full (~96 µs/op at a full 1000-entry queue). Switching to
  `Queue.removeFirst()` made it O(1); the table above is after that fix.

These are single-process micro-benchmarks, not a capacity plan. Real throughput
depends on the gateway, payload size and network.
