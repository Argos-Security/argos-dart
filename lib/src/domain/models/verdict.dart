/// Normalized verdict constants returned by the Argos gateway.
class Verdict {
  static const String allow = 'ALLOW';
  static const String block = 'BLOCK';
  static const String flag  = 'FLAG';

  static bool isBlock(String? raw) =>
      raw != null && raw.toUpperCase() == block;
}
