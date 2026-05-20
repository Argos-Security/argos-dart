import 'verdict.dart';

class ArgosEvent {
  final String? id;
  final String? eventId;
  final String? sessionId;
  final String? environmentId;
  final String? signal;
  final double? anomalyScore;
  final Map<String, dynamic>? decision;
  final Map<String, dynamic>? payload;

  const ArgosEvent({
    this.id,
    this.eventId,
    this.sessionId,
    this.environmentId,
    this.signal,
    this.anomalyScore,
    this.decision,
    this.payload,
  });

  factory ArgosEvent.fromJson(Map<String, dynamic> json) => ArgosEvent(
        id: json['id'] as String?,
        eventId: (json['eventId'] ?? json['event_id'] ?? json['eventID']) as String?,
        sessionId: json['session_id'] as String?,
        environmentId: json['environment_id'] as String?,
        signal: json['signal'] as String?,
        anomalyScore: (json['anomaly_score'] as num?)?.toDouble(),
        decision: json['decision'] as Map<String, dynamic>?,
        payload: json['payload'] as Map<String, dynamic>?,
      );

  String get verdict {
    final raw = signal ?? (decision?['verdict'] as String?);
    return (raw ?? '').toUpperCase();
  }

  bool get isBlocked => Verdict.isBlock(verdict);

  Map<String, dynamic> get json => {
        if (id != null) 'id': id,
        if (eventId != null) 'eventId': eventId,
        if (sessionId != null) 'session_id': sessionId,
        if (environmentId != null) 'environment_id': environmentId,
        if (signal != null) 'signal': signal,
        if (anomalyScore != null) 'anomaly_score': anomalyScore,
        if (decision != null) 'decision': decision,
        if (payload != null) 'payload': payload,
      };

  Map<String, dynamic> toJson() => json;
}
