import 'package:flutter/foundation.dart';

import '../../models/user_profile.dart';
import '../api_client.dart';

export '../api_client.dart' show SessionSuperseded;

/// Session identity for delayed work: the generation changes whenever the
/// signed-in credentials are replaced or cleared.
class SessionRepository {
  const SessionRepository._();

  static int get generation => ApiClient.instance.sessionGeneration;

  static bool isCurrent(int generation) =>
      ApiClient.instance.sessionGeneration == generation;

  /// Called when a session ends so protected routes/controllers are disposed.
  static VoidCallback? onInvalidated;

  static void invalidateScopes() => onInvalidated?.call();

  /// Merges a profile response into [current] keeping only fields the server
  /// actually confirmed. Omitted preferences and quota keep their old values.
  static UserProfile mergeConfirmed(UserProfile? current, UserProfile next) {
    final confirmedQuota = next.quota;
    final keepQuota = confirmedQuota == null ? current?.quota : null;
    final quota = confirmedQuota ?? keepQuota;
    return UserProfile(
      id: next.id.isNotEmpty ? next.id : current?.id ?? '',
      name: next.name.isNotEmpty ? next.name : current?.name ?? '',
      identityNumber: next.identityNumber.isNotEmpty
          ? next.identityNumber
          : current?.identityNumber ?? '',
      email: next.email.isNotEmpty ? next.email : current?.email ?? '',
      role: next.role.isNotEmpty ? next.role : current?.role ?? 'student',
      program: next.program ?? current?.program,
      unit: next.unit ?? current?.unit,
      notificationsEnabled: next.notificationsConfirmed
          ? next.notificationsEnabled
          : current?.notificationsEnabled ?? next.notificationsEnabled,
      monthlyQuotaUsed: quota?.used ?? current?.monthlyQuotaUsed ?? 0,
      monthlyQuotaLimit: quota?.limit ?? current?.monthlyQuotaLimit ?? 10,
      monthlyQuotaRemaining:
          quota?.remaining ?? current?.monthlyQuotaRemaining ?? 10,
      quota: quota,
    );
  }
}
