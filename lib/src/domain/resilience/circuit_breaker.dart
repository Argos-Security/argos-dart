import '../../ports/outbound/clock.dart';

enum CircuitState { closed, open, halfOpen }

/// Pure state machine: counts consecutive failures, opens after `threshold`
/// hits, auto-closes after `timeout`. Time is read via [Clock] so tests can
/// skip forward without actual sleeping.
class CircuitBreaker {
  final int threshold;
  final Duration timeout;
  final Clock _clock;

  int _failures = 0;
  CircuitState _state = CircuitState.closed;
  DateTime? _lastFailureTime;

  CircuitBreaker({
    required this.threshold,
    required this.timeout,
    Clock? clock,
  }) : _clock = clock ?? const SystemClock();

  bool get isOpen {
    if (_state == CircuitState.open) {
      if (_lastFailureTime != null &&
          _clock.now().difference(_lastFailureTime!) > timeout) {
        _state = CircuitState.halfOpen;
        return false;
      }
      return true;
    }
    return false;
  }

  void recordSuccess() {
    _failures = 0;
    _state = CircuitState.closed;
  }

  void recordFailure() {
    _failures++;
    _lastFailureTime = _clock.now();
    if (_failures >= threshold) _state = CircuitState.open;
  }
}
