import 'spec_validation_violation.dart';

class SdkValidationResult {
  final bool valid;
  final bool routeMatched;
  final String? matchedPath;
  final List<SdkValidationViolation> violations;

  const SdkValidationResult({
    required this.valid,
    required this.routeMatched,
    this.matchedPath,
    this.violations = const [],
  });

  Map<String, dynamic> toJson() => {
        'valid': valid,
        'route_matched': routeMatched,
        if (matchedPath != null) 'matched_path': matchedPath,
        'violations': violations.map((v) => v.toJson()).toList(),
      };
}
