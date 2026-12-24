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
    this.monthlyQuotaUsed = 0,
    this.monthlyQuotaLimit = 10,
    this.monthlyQuotaRemaining = 10,
  });

  final String id;
  final String name;
  final String identityNumber;
  final String email;
  final String role;
  final String? program;
  final String? unit;
  final bool notificationsEnabled;
  final int monthlyQuotaUsed;
  final int monthlyQuotaLimit;
  final int monthlyQuotaRemaining;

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
    int? monthlyQuotaUsed,
    int? monthlyQuotaLimit,
    int? monthlyQuotaRemaining,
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
      monthlyQuotaUsed: monthlyQuotaUsed ?? this.monthlyQuotaUsed,
      monthlyQuotaLimit: monthlyQuotaLimit ?? this.monthlyQuotaLimit,
      monthlyQuotaRemaining:
          monthlyQuotaRemaining ?? this.monthlyQuotaRemaining,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'identityNumber': identityNumber,
      'email': email,
      'role': role,
      'program': program,
      'unit': unit,
      'notificationsEnabled': notificationsEnabled,
      'monthlyQuota': {
        'used': monthlyQuotaUsed,
        'limit': monthlyQuotaLimit,
        'remaining': monthlyQuotaRemaining,
      },
    };
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final quota = json['monthlyQuota'] as Map<String, dynamic>?;
    return UserProfile(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      identityNumber: json['identityNumber'] as String? ?? '',
      email: json['email'] as String? ?? '',
      role: json['role'] as String? ?? 'student',
      program: json['program'] as String?,
      unit: json['unit'] as String?,
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      monthlyQuotaUsed: (quota?['used'] as num?)?.toInt() ?? 0,
      monthlyQuotaLimit: (quota?['limit'] as num?)?.toInt() ?? 10,
      monthlyQuotaRemaining: (quota?['remaining'] as num?)?.toInt() ?? 10,
    );
  }
}
