class BlocklistEntry {
  final String? id;
  final String? type;
  final String? value;
  final String? reason;
  final String? environmentId;
  final DateTime? createdAt;

  const BlocklistEntry({
    this.id,
    this.type,
    this.value,
    this.reason,
    this.environmentId,
    this.createdAt,
  });

  factory BlocklistEntry.fromJson(Map<String, dynamic> json) => BlocklistEntry(
        id: (json['id'] ?? json['_id']) as String?,
        type: json['type'] as String?,
        value: json['value'] as String?,
        reason: json['reason'] as String?,
        environmentId: json['environment_id'] as String?,
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'].toString())
            : null,
      );

  bool get isIp   => type == 'ip';
  bool get isUser => type == 'user';
}
