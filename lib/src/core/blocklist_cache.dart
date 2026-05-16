class _CacheEntry {
  final bool blocked;
  final String? reason;
  final DateTime expiresAt;

  _CacheEntry(this.blocked, this.reason, this.expiresAt);
}

class BlocklistCache {
  final Duration ttl;
  final Map<String, _CacheEntry> _cache = {};

  BlocklistCache({required this.ttl});

  (bool, String?)? get(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expiresAt)) {
      _cache.remove(key);
      return null;
    }
    return (entry.blocked, entry.reason);
  }

  void set(String key, bool blocked, String? reason) {
    _cache[key] = _CacheEntry(blocked, reason, DateTime.now().add(ttl));
  }

  void invalidate(String key) {
    _cache.remove(key);
  }

  void clear() {
    _cache.clear();
  }
}
