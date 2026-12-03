## [1.0.1]

### Changed

- Public documentation homepage and consistent naming. No runtime behaviour
  changes.

# Changelog

All notable changes to `argos_sdk` are documented here. This project follows
[Semantic Versioning](https://semver.org/).

## [1.0.0] — 2026-12-03

### Added
- Real-time request ingestion (`/api/v1/ingest`) with `ALLOW` / `BLOCK`
  verdict normalisation and fail-open semantics.
- Framework adapters for Shelf, Dart Frog, Conduit, Alfred, Serverpod,
  Appwrite Cloud Functions and Firebase Functions (experimental).
- Rack-style blocklist checks with an in-process TTL cache.
- Circuit breaker and configurable retry strategy (none/linear/exponential).
- OpenAPI request validation attached to event metadata as `sdk_validation`.
- Async event queue with batched flushing.
- `BlocklistEntry.toJson()` so admin endpoints can serialise entries.

### Fixed
- The async queue used `List.removeAt(0)` and became O(queueSize) per enqueue
  once full; it now uses a `Queue` with O(1) eviction.
- The demo's `/api/argos/blocklist` endpoint returned a 500 because
  `BlocklistEntry` could not be JSON-encoded, and the unblock-all route
  contained dead, analyzer-rejected branches.
- Removed a hardcoded API key from the demo server.

[1.0.0]: https://github.com/Argos-Security/argos-dart/releases/tag/v1.0.0
