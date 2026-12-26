import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../config/network/api_client.dart';
import '../../feature/auth/data/auth_service.dart';
import '../../feature/profile/data/models/user_profile.dart';
import '../services/credential_store.dart';
import 'account_scope.dart';
import 'sync_coordinator.dart';

export '../../config/network/api_client.dart' show SessionSuperseded;

/// Lifecycle of the signed-in session. [unavailable] means stored credentials
/// exist but the server could not be reached to validate them; no profile is
/// exposed until a retry succeeds.
enum SessionStatus {
  unknown,
  restoring,
  authenticated,
  unauthenticated,
  unavailable,
}

/// Owns authenticated identity, credentials, profile and session lifetime.
/// Login, registration and profile views delegate here; the transport only
/// reads the current access token through [ApiClient].
class SessionRepository extends GetxController {
  SessionRepository._() {
    // A rotated pair is persisted before any replay so a crash cannot keep the
    // old credential; the transport only publishes the rotation.
    ApiClient.instance.onTokensRefreshed = (access, refresh) async {
      final session = ApiClient.instance.sessionGeneration;
      if (!SessionRepository.isCurrent(session)) return;
      await applyRefreshedTokens(access, refresh, session);
    };
    // One authenticated event drives startup, login and registration sync.
    onAuthenticated = ({required bool restored}) {
      unawaited(SyncCoordinator.instance.syncFromServer());
    };
  }

  static SessionRepository? _instance;

  static SessionRepository get instance {
    if (Get.isRegistered<SessionRepository>()) {
      return Get.find<SessionRepository>();
    }
    final controller = _instance ??= SessionRepository._();
    Get.put<SessionRepository>(controller, permanent: true);
    return controller;
  }

  final CredentialStore _credentials = CredentialStore();

  AuthApi get _api => Get.isRegistered<AuthApi>()
      ? Get.find<AuthApi>()
      : const ApiClientAuthApi();

  /// Reactive session fields. `update()` is still called on every change so
  /// `addListener` consumers keep firing; `Obx` views read the `.obs` values.
  final Rxn<UserProfile> _currentUser = Rxn<UserProfile>();
  final RxnString _accessToken = RxnString();
  final RxnString _refreshToken = RxnString();
  final RxBool _isLoading = false.obs;
  final Rx<SessionStatus> _status = SessionStatus.unknown.obs;

  UserProfile? get currentUser => _currentUser.value;
  set currentUser(UserProfile? value) => _currentUser.value = value;

  String? get accessToken => _accessToken.value;
  set accessToken(String? value) => _accessToken.value = value;

  String? get refreshToken => _refreshToken.value;
  set refreshToken(String? value) => _refreshToken.value = value;

  bool get isLoading => _isLoading.value;
  set isLoading(bool value) => _isLoading.value = value;

  SessionStatus get status => _status.value;
  set status(SessionStatus value) => _status.value = value;

  /// Fired once whenever a session becomes authenticated (restore, login or
  /// registration). Startup, login and registration sync all flow from this
  /// single event; [restored] tells listeners whether the session came from
  /// stored credentials.
  void Function({required bool restored})? onAuthenticated;

  bool get isLoggedIn => currentUser != null;
  bool get isAuthenticatedWithServer =>
      status != SessionStatus.unavailable &&
      accessToken != null &&
      accessToken!.isNotEmpty;
  bool get isAdmin => currentUser?.isAdmin ?? false;

  String get displayName => currentUser?.name ?? '';
  String get displayIdentity => currentUser?.identityNumber ?? '';
  String get displayEmail => currentUser?.email ?? '';

  /// Tells every GetBuilder listening to the session owner to rebuild.
  void _notify() {
    if (Get.isRegistered<SessionRepository>()) update();
  }

  /// Restores stored credentials and validates them with the server before
  /// exposing any profile. Transient failures leave the session unavailable
  /// (retry or logout), never authenticated from the cached profile alone.
  Future<void> restore() async {
    status = SessionStatus.restoring;
    _notify();
    StoredCredentials? restored;
    try {
      restored = await _credentials.read();
    } catch (_) {
      restored = null;
    }
    if (restored == null) {
      _clearMemory();
      status = SessionStatus.unauthenticated;
      _notify();
      return;
    }
    accessToken = restored.accessToken;
    refreshToken = restored.refreshToken.isEmpty ? null : restored.refreshToken;
    ApiClient.instance.setTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    final session = ApiClient.instance.sessionGeneration;
    try {
      final profile = await _api.getMe();
      if (!SessionRepository.isCurrent(session)) return;
      currentUser = mergeConfirmed(restored.profile, profile);
      await _persistCredentials(session: session);
      status = SessionStatus.authenticated;
      _notify();
      onAuthenticated?.call(restored: true);
    } on SessionSuperseded {
      // A newer login or logout took over while validation was in flight.
    } catch (error) {
      if (!SessionRepository.isCurrent(session)) return;
      if (_isRejected(error)) {
        // Invalid or revoked credentials end the session.
        await _endLocalSession();
        status = SessionStatus.unauthenticated;
      } else {
        // Transient outage: keep the stored pair for retry, expose no profile.
        currentUser = null;
        status = SessionStatus.unavailable;
      }
      _notify();
    }
  }

  /// Retries validation of stored credentials after an outage.
  Future<void> retryRestore() async {
    if (status != SessionStatus.unavailable) return;
    await restore();
  }

  /// Clears the unavailable state locally without exposing any profile.
  Future<void> logout() async {
    final hadServerSession = isAuthenticatedWithServer;
    final capturedAccess = accessToken;
    final capturedRefresh = refreshToken;

    // Invalidate locally before any remote call so in-flight work is discarded.
    ApiClient.instance.clearTokens();
    _clearMemory();
    status = SessionStatus.unauthenticated;
    _notify();
    SessionRepository.invalidateScopes();
    await AccountScope.clear();
    if (hadServerSession) {
      unawaited(
        _api
            .logout(capturedRefresh ?? '', accessToken: capturedAccess)
            .catchError((_) {}),
      );
    }
    await _credentials.clear();
  }

  Future<UserProfile> login(String identity, String password) async {
    isLoading = true;
    _notify();
    try {
      final data = await _api.login(identity, password);
      await _applyAuthResponse(data);
      status = SessionStatus.authenticated;
      // Confirm the profile against the server; login payload is provisional.
      try {
        await refreshProfile();
      } catch (_) {}
      _notify();
      onAuthenticated?.call(restored: false);
      return currentUser!;
    } finally {
      isLoading = false;
      _notify();
    }
  }

  Future<UserProfile> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) async {
    isLoading = true;
    _notify();
    try {
      final data = await _api.register(
        name: name,
        identityNumber: identityNumber,
        email: email,
        password: password,
        role: role,
      );
      await _applyAuthResponse(data);
      status = SessionStatus.authenticated;
      _notify();
      onAuthenticated?.call(restored: false);
      return currentUser!;
    } finally {
      isLoading = false;
      _notify();
    }
  }

  /// Re-fetches the confirmed profile for the current session. Propagates
  /// [SessionSuperseded] when the account changed while the request was in
  /// flight so callers discard the result.
  Future<void> refreshProfile() async {
    if (!isAuthenticatedWithServer) return;
    final session = SessionRepository.generation;
    final profile = await _api.getMe();
    if (!SessionRepository.isCurrent(session)) throw const SessionSuperseded();
    currentUser = profile;
    await _persistCredentials(session: session);
    _notify();
  }

  /// Best-effort preference update; the confirmed profile is merged when the
  /// session has not moved on.
  Future<void> updateNotificationsEnabled(bool enabled) async {
    if (currentUser == null) return;
    final session = SessionRepository.generation;
    currentUser = currentUser!.copyWith(notificationsEnabled: enabled);
    await _persistCredentials(session: session);
    _notify();
    if (isAuthenticatedWithServer) {
      try {
        final updated = await _api.updatePreferences(enabled);
        if (!SessionRepository.isCurrent(session)) return;
        currentUser = mergeConfirmed(currentUser, updated);
        await _persistCredentials(session: session);
        _notify();
      } catch (_) {}
    }
  }

  /// Applies a rotated pair only while the originating session is current.
  Future<void> applyRefreshedTokens(
    String access,
    String refresh,
    int session,
  ) async {
    if (!SessionRepository.isCurrent(session)) return;
    accessToken = access;
    refreshToken = refresh;
    await _persistCredentials(session: session);
    _notify();
  }

  /// Test-only: synchronous reset without touching backend or storage.
  void logoutForTest() {
    _clearMemory();
    status = SessionStatus.unknown;
    isLoading = false;
  }

  Future<void> _applyAuthResponse(Map<String, dynamic> data) async {
    accessToken = data['accessToken'] as String?;
    refreshToken = data['refreshToken'] as String?;
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    ApiClient.instance.setTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    await _persistCredentials();
  }

  /// Persists the whole session record only while the originating session is
  /// still current, so a late save never overwrites a newer account.
  Future<void> _persistCredentials({int? session}) async {
    final profile = currentUser;
    if (profile == null) return;
    final origin = session ?? ApiClient.instance.sessionGeneration;
    if (!SessionRepository.isCurrent(origin)) return;
    await _credentials.write(
      account: profile.identityNumber,
      accessToken: accessToken,
      refreshToken: refreshToken,
      profile: profile,
    );
  }

  Future<void> _endLocalSession() async {
    ApiClient.instance.clearTokens();
    _clearMemory();
    await _credentials.clear();
  }

  void _clearMemory() {
    currentUser = null;
    accessToken = null;
    refreshToken = null;
  }

  static bool _isRejected(Object error) {
    if (error is ApiException) {
      return error.kind == ApiErrorKind.authentication ||
          error.kind == ApiErrorKind.forbidden ||
          error.statusCode == 401 ||
          error.statusCode == 403;
    }
    return false;
  }

  // ==========================================
  // Shared session identity for delayed work
  // ==========================================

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
