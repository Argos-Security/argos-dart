import 'dart:math';
import '../config.dart';

class RetryCalculator {
  final RetryStrategy strategy;
  final Duration baseDelay;
  final Duration maxDelay;
  final bool jitter;

  RetryCalculator({
    required this.strategy,
    required this.baseDelay,
    required this.maxDelay,
    required this.jitter,
  });

  Duration calculateDelay(int attempt) {
    if (strategy == RetryStrategy.none) return Duration.zero;

    Duration delay;
    if (strategy == RetryStrategy.exponential) {
      final ms = baseDelay.inMilliseconds * pow(2, attempt - 1).toInt();
      delay = Duration(milliseconds: ms);
    } else {
      delay = Duration(milliseconds: baseDelay.inMilliseconds * attempt);
    }

    if (delay > maxDelay) delay = maxDelay;

    if (jitter) {
      final factor = 0.5 + Random().nextDouble() * 0.5;
      delay = Duration(milliseconds: (delay.inMilliseconds * factor).round());
    }

    return delay;
  }
}
