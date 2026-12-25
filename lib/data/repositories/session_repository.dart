import 'package:flutter/foundation.dart';

import '../../config/network/api_client.dart';
import '../../feature/auth/data/auth_service.dart';
import '../../feature/profile/data/models/user_profile.dart';

export '../../../../config/network/api_client.dart' show SessionSuperseded;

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

  /// Fetches the current profile from the server and keeps the confirmed
  /// fields; returns null when nothing new was confirmed. Transient failures
  /// are swallowed so offline sessions keep their last confirmed profile.
  static Future<UserProfile?> refreshConfirmedProfile(
    UserProfile? current, {
    AuthApi? api,
  }) async {
    final session = generation;
    final authApi = api ?? const ApiClientAuthApi();
    try {
      final fetched = await authApi.getMe();
      if (!isCurrent(session)) return null;
      return mergeConfirmed(current, fetched);
    } catch (_) {
      return null;
    }
  }

  /// Saves the notification preference and returns the confirmed profile, or
  /// null when the change was refused or the session moved on.
  static Future<UserProfile?> saveConfirmedPreference(
    UserProfile? current,
    bool enabled, {
    AuthApi? api,
  }) async {
    final session = generation;
    final authApi = api ?? const ApiClientAuthApi();
    final updated = await authApi.updatePreferences(enabled);
    if (!isCurrent(session)) return null;
    return mergeConfirmed(current, updated);
  }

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
