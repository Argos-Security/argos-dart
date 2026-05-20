/// Outbound port for diagnostics. Host apps may swap in any logger
/// (`logging` package, `logger`, etc.) without touching SDK code.
abstract class Diagnostics {
  void info(String message);
  void warn(String message);
  void error(String message);
}

/// Default [Diagnostics] — writes to stdout with `[Argos-SDK]` prefix.
class StdoutDiagnostics implements Diagnostics {
  const StdoutDiagnostics();
  @override
  void info(String m) {
    // ignore: avoid_print
    print('[Argos-SDK] $m');
  }
  @override
  void warn(String m) {
    // ignore: avoid_print
    print('[Argos-SDK] $m');
  }
  @override
  void error(String m) {
    // ignore: avoid_print
    print('[Argos-SDK] $m');
  }
}
