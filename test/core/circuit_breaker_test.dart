import 'package:test/test.dart';
import 'package:argos_sdk/src/domain/resilience/circuit_breaker.dart';

void main() {
  group('CircuitBreaker', () {
    test('starts closed', () {
      final cb = CircuitBreaker(threshold: 3, timeout: const Duration(seconds: 60));
      expect(cb.isOpen, isFalse);
    });

    test('opens after threshold failures', () {
      final cb = CircuitBreaker(threshold: 3, timeout: const Duration(seconds: 60));
      cb.recordFailure();
      cb.recordFailure();
      expect(cb.isOpen, isFalse);
      cb.recordFailure();
      expect(cb.isOpen, isTrue);
    });

    test('resets to closed after success', () {
      final cb = CircuitBreaker(threshold: 2, timeout: const Duration(seconds: 60));
      cb.recordFailure();
      cb.recordFailure();
      expect(cb.isOpen, isTrue);
      cb.recordSuccess();
      expect(cb.isOpen, isFalse);
    });

    test('transitions to halfOpen after timeout', () async {
      final cb = CircuitBreaker(
        threshold: 1,
        timeout: const Duration(milliseconds: 50),
      );
      cb.recordFailure();
      expect(cb.isOpen, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(cb.isOpen, isFalse); // halfOpen → not blocking
    });

    test('does not record success on non-2xx (caller responsibility)', () {
      final cb = CircuitBreaker(threshold: 2, timeout: const Duration(seconds: 60));
      // Simulate 5xx — caller should NOT call recordSuccess
      cb.recordFailure();
      cb.recordFailure();
      expect(cb.isOpen, isTrue);
    });
  });
}
