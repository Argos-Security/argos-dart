class ArgosDecision {
  final String? verdict;
  final String? reason;
  final double? confidence;
  final List<String>? rules;

  const ArgosDecision({
    this.verdict,
    this.reason,
    this.confidence,
    this.rules,
  });

  factory ArgosDecision.fromJson(Map<String, dynamic> json) => ArgosDecision(
        verdict: json['verdict'] as String?,
        reason: json['reason'] as String?,
        confidence: (json['confidence'] as num?)?.toDouble(),
        rules: (json['rules'] as List<dynamic>?)?.cast<String>(),
      );

  bool get isBlock => (verdict ?? '').toUpperCase() == 'BLOCK';
}
