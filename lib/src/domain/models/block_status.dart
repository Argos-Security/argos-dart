/// Aggregate of IP + user blocklist lookups for a single request.
class BlockStatus {
  bool blocked;
  String? blockReason;
  bool ipBlocked;
  String? ipReason;
  bool userBlocked;
  String? userReason;

  BlockStatus({
    this.blocked = false,
    this.blockReason,
    this.ipBlocked = false,
    this.ipReason,
    this.userBlocked = false,
    this.userReason,
  });

  /// Wire-format representation used by host apps that previously consumed
  /// the legacy `Map<String, dynamic>` shape.
  Map<String, dynamic> toJson() => {
        'blocked': blocked,
        'block_reason': blockReason,
        'ip_blocked': ipBlocked,
        'ip_reason': ipReason,
        'user_blocked': userBlocked,
        'user_reason': userReason,
      };
}
