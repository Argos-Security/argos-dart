import '../../domain/caching/blocklist_cache.dart';
import '../../domain/models/block_status.dart';
import '../../domain/resilience/circuit_breaker.dart';
import '../../ports/outbound/argos_transport.dart';
import '../../ports/outbound/transport_request.dart';
import '../services/response_interpreter.dart';

class CheckAccessUseCase {
  final ArgosTransport _transport;
  final BlocklistCache _cache;
  final CircuitBreaker _breaker;

  CheckAccessUseCase({
    required ArgosTransport transport,
    required BlocklistCache cache,
    required CircuitBreaker breaker,
  })  : _transport = transport,
        _cache = cache,
        _breaker = breaker;

  Future<(bool, String?)> isIpBlocked(String ip) =>
      _query('ip:$ip', '/api/v1/admin/blocklist/ip/check?ip=${Uri.encodeComponent(ip)}');

  Future<(bool, String?)> isUserBlocked(String userId) => _query(
        'user:$userId',
        '/api/v1/admin/blocklist/user/check?user_id=${Uri.encodeComponent(userId)}',
      );

  Future<BlockStatus> checkAccess({String? ip, String? userId}) async {
    final status = BlockStatus();

    if (ip != null) {
      final (blocked, reason) = await isIpBlocked(ip);
      if (blocked) {
        status
          ..ipBlocked = true
          ..ipReason = reason
          ..blocked = true
          ..blockReason = reason;
      }
    }

    if (userId != null) {
      final (blocked, reason) = await isUserBlocked(userId);
      if (blocked) {
        status
          ..userBlocked = true
          ..userReason = reason
          ..blocked = true
          ..blockReason = status.blockReason == null
              ? reason
              : '${status.blockReason}; $reason';
      }
    }
    return status;
  }

  Future<(bool, String?)> _query(String cacheKey, String endpoint) async {
    final cached = _cache.get(cacheKey);
    if (cached != null) return cached;
    if (_breaker.isOpen) return (false, null);

    try {
      final res = await _transport.send(TransportRequest('GET', endpoint));
      final parsed = ResponseInterpreter.interpret(res);
      final blocked = parsed['blocked'] as bool? ?? false;
      final reason  = parsed['reason']  as String?;
      _cache.set(cacheKey, blocked, reason);
      return (blocked, reason);
    } catch (_) {
      return (false, null);
    }
  }
}
