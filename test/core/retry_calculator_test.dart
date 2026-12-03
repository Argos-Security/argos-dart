import 'dart:math';

import 'package:test/test.dart';
import 'package:argos_sdk/src/domain/configuration/argos_config.dart';
import 'package:argos_sdk/src/domain/resilience/retry_calculator.dart';

RetryCalculator _calc(
  RetryStrategy strategy, {
  int baseMs = 100,
  int maxMs = 5000,
  bool jitter = false,
  Random? random,
}) =>
    RetryCalculator(
      strategy: strategy,
      baseDelay: Duration(milliseconds: baseMs),
      maxDelay: Duration(milliseconds: maxMs),
      jitter: jitter,
      random: random,
    );

void main() {
  group('RetryCalculator', () {
    test('none strategy never waits', () {
      final c = _calc(RetryStrategy.none);
      expect(c.calculateDelay(1), Duration.zero);
      expect(c.calculateDelay(5), Duration.zero);
    });

    test('linear strategy grows by one base delay per attempt', () {
      final c = _calc(RetryStrategy.linear);
      expect(c.calculateDelay(1), const Duration(milliseconds: 100));
      expect(c.calculateDelay(2), const Duration(milliseconds: 200));
      expect(c.calculateDelay(3), const Duration(milliseconds: 300));
    });

    test('exponential strategy doubles per attempt', () {
      final c = _calc(RetryStrategy.exponential);
      expect(c.calculateDelay(1), const Duration(milliseconds: 100));
      expect(c.calculateDelay(2), const Duration(milliseconds: 200));
      expect(c.calculateDelay(3), const Duration(milliseconds: 400));
      expect(c.calculateDelay(4), const Duration(milliseconds: 800));
    });

    test('caps at maxDelay', () {
      final c = _calc(RetryStrategy.exponential, maxMs: 500);
      expect(c.calculateDelay(10), const Duration(milliseconds: 500));
    });

    test('jitter stays within 50–100% of the capped delay', () {
      final c = _calc(
        RetryStrategy.exponential,
        baseMs: 1000,
        maxMs: 5000,
        jitter: true,
        random: Random(42),
      );
      final first = c.calculateDelay(1).inMilliseconds;
      expect(first, inInclusiveRange(500, 1000));
      final capped = c.calculateDelay(10).inMilliseconds;
      expect(capped, inInclusiveRange(2500, 5000));
    });
  });
}
