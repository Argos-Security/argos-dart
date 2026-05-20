/// Argos Security SDK for Dart.
///
/// Hexagonal architecture:
///   • domain/        pure business logic, no I/O
///   • ports/         interfaces (inbound + outbound)
///   • application/   use cases composing the ports
///   • adapters/      concrete outbound port implementations (http/…)
///   • composition/   ArgosClient — wires everything together
library;

// ── Composition root + inbound port ──────────────────────────────────────
export 'src/composition/argos_client.dart';
export 'src/ports/inbound/argos_client.dart' show IArgosClient;

// ── Domain — public types ────────────────────────────────────────────────
export 'src/domain/configuration/argos_config.dart';
export 'src/domain/errors/errors.dart';
export 'src/domain/models/event.dart';
export 'src/domain/models/decision.dart';
export 'src/domain/models/blocklist_entry.dart';
export 'src/domain/models/block_status.dart';
export 'src/domain/models/verdict.dart';
export 'src/domain/events/payload_builder.dart' show buildPacket;
export 'src/domain/validation/metadata_validator.dart' show validateMetadata;
export 'src/domain/validation/spec_validation_result.dart';
export 'src/domain/validation/spec_validation_violation.dart';

// ── Ports (for tests + custom adapters) ──────────────────────────────────
export 'src/ports/outbound/argos_transport.dart';
export 'src/ports/outbound/transport_request.dart';
export 'src/ports/outbound/transport_response.dart';
export 'src/ports/outbound/spec_source.dart';
export 'src/ports/outbound/clock.dart';
export 'src/ports/outbound/diagnostics.dart';

// ── Application services exposed for advanced users ──────────────────────
export 'src/application/services/spec_validation_service.dart';

// ── Framework middlewares (driving adapters) ─────────────────────────────
export 'src/middleware/shelf_middleware.dart';
export 'src/middleware/dart_frog_middleware.dart';
export 'src/middleware/conduit_middleware.dart';
export 'src/middleware/alfred_middleware.dart';
export 'src/middleware/serverpod_middleware.dart';
export 'src/middleware/appwrite_middleware.dart';
export 'src/middleware/firebase_middleware.dart';
