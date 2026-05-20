import '../../ports/outbound/clock.dart';

class _Entry {
  final bool blocked;
  final String? reason;
  final DateTime expiresAt;
  _Entry(this.blocked, this.reason, this.expiresAt);
}

/// Process-local cache of blocklist lookups. Time is read via [Clock] so
/// tests can advance TTLs without sleeping.
class BlocklistCache {
  final Duration ttl;
  final Clock _clock;
  final Map<String, _Entry> _cache = {};

  BlocklistCache({required this.ttl, Clock? clock})
      : _clock = clock ?? const SystemClock();

  (bool, String?)? get(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (_clock.now().isAfter(entry.expiresAt)) {
      _cache.remove(key);
      return null;
    }
    return (entry.blocked, entry.reason);
  }

  void set(String key, bool blocked, String? reason) {
    _cache[key] = _Entry(blocked, reason, _clock.now().add(ttl));
  }

  void invalidate(String key) => _cache.remove(key);
  void clear() => _cache.clear();
}
