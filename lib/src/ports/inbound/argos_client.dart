import '../../application/services/spec_validation_service.dart';
import '../../domain/configuration/argos_config.dart';
import '../../domain/models/block_status.dart';
import '../../domain/models/blocklist_entry.dart';
import '../../domain/models/event.dart';

/// Inbound port: the public facade exposed to host apps and framework
/// middlewares. Implemented by `ArgosClient` in the composition root.
abstract class IArgosClient {
  ArgosConfig get config;
  SpecValidationService get specValidator;

  Future<ArgosEvent> ingest(
    Map<String, dynamic> payload, [
    Map<String, dynamic>? metadata,
  ]);

  Future<List<ArgosEvent>> ingestBatch(
    List<Map<String, dynamic>> payloads, [
    List<Map<String, dynamic>?>? metadatas,
  ]);

  void queueEvent(Map<String, dynamic> payload, [Map<String, dynamic>? metadata]);

  Future<(bool, String?)> isBlocked(String ip);
  Future<(bool, String?)> isUserBlocked(String userId);
  Future<BlockStatus> checkAccess({String? ip, String? userId});

  Future<void> blockIp(String ip, String envId, [String? reason]);
  Future<void> blockUser(String userId, String envId, [String? reason]);
  Future<void> unblock(String entryId);
  Future<List<BlocklistEntry>> listBlocklist();

  Future<bool> healthCheck();

  String normalizeVerdict(Map<String, dynamic> event);
  bool   isBlockedVerdict(Map<String, dynamic> event);

  void close();
}
