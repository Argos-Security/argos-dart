class SdkValidationViolation {
  final String type;
  final String? field;
  final String message;
  final int severity;

  const SdkValidationViolation({
    required this.type,
    this.field,
    required this.message,
    required this.severity,
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        if (field != null) 'field': field,
        'message': message,
        'severity': severity,
      };
}
