/// Server-reported monthly booking quota. Values are null when the payload
/// did not include them, so an unknown quota is never shown as zero or ten.
class MonthlyQuota {
  const MonthlyQuota({this.used, this.limit, this.remaining});

  final int? used;
  final int? limit;
  final int? remaining;

  bool get isKnown => used != null && limit != null && remaining != null;

  Map<String, dynamic> toJson() => {
    'used': used,
    'limit': limit,
    'remaining': remaining,
  };

  factory MonthlyQuota.fromJson(Map<String, dynamic> json) => MonthlyQuota(
    used: (json['used'] as num?)?.toInt(),
    limit: (json['limit'] as num?)?.toInt(),
    remaining: (json['remaining'] as num?)?.toInt(),
  );
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.identityNumber,
    required this.email,
    required this.role,
    this.program,
    this.unit,
    this.notificationsEnabled = true,
    this.notificationsConfirmed = true,
    this.monthlyQuotaUsed = 0,
    this.monthlyQuotaLimit = 10,
    this.monthlyQuotaRemaining = 10,
    this.quota,
  });

  final String id;
  final String name;
  final String identityNumber;
  final String email;
  final String role;
  final String? program;
  final String? unit;
  final bool notificationsEnabled;

  /// False when the response omitted `notificationsEnabled`.
  final bool notificationsConfirmed;
  final int monthlyQuotaUsed;
  final int monthlyQuotaLimit;
  final int monthlyQuotaRemaining;

  /// Confirmed quota from the server; null when the response omitted it.
  final MonthlyQuota? quota;

  bool get isAdmin => role.toLowerCase() == 'admin';

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'SG';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? id,
    String? name,
    String? identityNumber,
    String? email,
    String? role,
    String? program,
    String? unit,
    bool? notificationsEnabled,
    bool? notificationsConfirmed,
    int? monthlyQuotaUsed,
    int? monthlyQuotaLimit,
    int? monthlyQuotaRemaining,
    MonthlyQuota? quota,
  }) {
    return UserProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      identityNumber: identityNumber ?? this.identityNumber,
      email: email ?? this.email,
      role: role ?? this.role,
      program: program ?? this.program,
      unit: unit ?? this.unit,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      notificationsConfirmed:
          notificationsConfirmed ?? this.notificationsConfirmed,
      monthlyQuotaUsed: monthlyQuotaUsed ?? this.monthlyQuotaUsed,
      monthlyQuotaLimit: monthlyQuotaLimit ?? this.monthlyQuotaLimit,
      monthlyQuotaRemaining:
          monthlyQuotaRemaining ?? this.monthlyQuotaRemaining,
      quota: quota ?? this.quota,
    );
  }

  Map<String, dynamic> toJson() {
    final confirmed = quota;
    return {
      'id': id,
      'name': name,
      'identityNumber': identityNumber,
      'email': email,
      'role': role,
      'program': program,
      'unit': unit,
      if (notificationsConfirmed) 'notificationsEnabled': notificationsEnabled,
      // Legacy fields stay on the model; an unknown confirmed quota is
      // omitted so reloads cannot turn it into zero or ten.
      if (confirmed != null) 'monthlyQuota': confirmed.toJson(),
    };
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawQuota = json['monthlyQuota'] as Map<String, dynamic>?;
    final quota = rawQuota == null ? null : MonthlyQuota.fromJson(rawQuota);
    return UserProfile(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      identityNumber: json['identityNumber'] as String? ?? '',
      email: json['email'] as String? ?? '',
      role: json['role'] as String? ?? 'student',
      program: json['program'] as String?,
      unit: json['unit'] as String?,
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      notificationsConfirmed: json['notificationsEnabled'] is bool,
      monthlyQuotaUsed: quota?.used ?? 0,
      monthlyQuotaLimit: quota?.limit ?? 10,
      monthlyQuotaRemaining: quota?.remaining ?? 10,
      quota: quota,
    );
  }
}
