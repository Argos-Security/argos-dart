enum CircuitState { closed, open, halfOpen }

class CircuitBreaker {
  final int threshold;
  final Duration timeout;

  int _failures = 0;
  CircuitState _state = CircuitState.closed;
  DateTime? _lastFailureTime;

  CircuitBreaker({required this.threshold, required this.timeout});

  bool get isOpen {
    if (_state == CircuitState.open) {
      if (_lastFailureTime != null &&
          DateTime.now().difference(_lastFailureTime!) > timeout) {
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
    _lastFailureTime = DateTime.now();
    if (_failures >= threshold) {
      _state = CircuitState.open;
    }
  }
}
