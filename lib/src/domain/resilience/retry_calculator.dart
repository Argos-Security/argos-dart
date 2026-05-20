import 'dart:math';
import '../configuration/argos_config.dart';

/// Computes the delay before retry attempt N. Pure — no I/O, no sleeping.
class RetryCalculator {
  final RetryStrategy strategy;
  final Duration baseDelay;
  final Duration maxDelay;
  final bool jitter;
  final Random _random;

  RetryCalculator({
    required this.strategy,
    required this.baseDelay,
    required this.maxDelay,
    required this.jitter,
    Random? random,
  }) : _random = random ?? Random();

  Duration calculateDelay(int attempt) {
    if (strategy == RetryStrategy.none) return Duration.zero;

    Duration delay = strategy == RetryStrategy.exponential
        ? Duration(milliseconds: baseDelay.inMilliseconds * pow(2, attempt - 1).toInt())
        : Duration(milliseconds: baseDelay.inMilliseconds * attempt);

    if (delay > maxDelay) delay = maxDelay;

    if (jitter) {
      final factor = 0.5 + _random.nextDouble() * 0.5;
      delay = Duration(milliseconds: (delay.inMilliseconds * factor).round());
    }
    return delay;
  }
}
