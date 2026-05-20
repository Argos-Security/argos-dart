import 'package:test/test.dart';
import 'package:argos_sdk/src/domain/caching/blocklist_cache.dart';

void main() {
  group('BlocklistCache', () {
    test('returns null for unknown key', () {
      final cache = BlocklistCache(ttl: const Duration(seconds: 60));
      expect(cache.get('ip:1.2.3.4'), isNull);
    });

    test('returns stored value within TTL', () {
      final cache = BlocklistCache(ttl: const Duration(seconds: 60));
      cache.set('ip:1.2.3.4', true, 'banned');
      final result = cache.get('ip:1.2.3.4');
      expect(result, isNotNull);
      expect(result!.$1, isTrue);
      expect(result.$2, 'banned');
    });

    test('returns null after TTL expires', () async {
      final cache = BlocklistCache(ttl: const Duration(milliseconds: 50));
      cache.set('ip:1.2.3.4', true, 'banned');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(cache.get('ip:1.2.3.4'), isNull);
    });

    test('invalidate removes a key', () {
      final cache = BlocklistCache(ttl: const Duration(seconds: 60));
      cache.set('ip:1.2.3.4', true, 'banned');
      cache.invalidate('ip:1.2.3.4');
      expect(cache.get('ip:1.2.3.4'), isNull);
    });

    test('clear removes all keys', () {
      final cache = BlocklistCache(ttl: const Duration(seconds: 60));
      cache.set('ip:1.1.1.1', true, null);
      cache.set('ip:2.2.2.2', false, null);
      cache.clear();
      expect(cache.get('ip:1.1.1.1'), isNull);
      expect(cache.get('ip:2.2.2.2'), isNull);
    });
  });
}
