/// Outbound port for time. Lets tests advance "now" without sleeping.
abstract class Clock {
  DateTime now();
}

/// Default [Clock] — wraps `DateTime.now()`.
class SystemClock implements Clock {
  const SystemClock();
  @override
  DateTime now() => DateTime.now();
}
