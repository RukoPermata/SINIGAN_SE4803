import 'dart:async';

import 'package:get/get.dart';

import '../../../config/network/api_client.dart';
import '../../../data/api_ports.dart';
import '../../../data/mock_data_store.dart';
import '../../../data/repositories/session_repository.dart';
import '../data/auth_service.dart';
import '../../profile/data/models/user_profile.dart';

/// Compatibility facade over [SessionRepository]. The repository owns identity,
/// profile and credential lifetime; this controller only forwards for existing
/// GetBuilder listeners and tests.
class AuthStore extends GetxController {
  AuthStore._internal() {
    registerProductionServices();
    SessionRepository.instance.onChanged = () => update();
    if (Get.find<AuthApi>() is ApiClientAuthApi) {
      ApiClient.instance.onTokensRefreshed = (access, refresh) async {
        final session = ApiClient.instance.sessionGeneration;
        if (!SessionRepository.isCurrent(session)) return;
        await SessionRepository.instance.applyRefreshedTokens(
          access,
          refresh,
          session,
        );
      };
    }
  }

  SessionRepository get _session => SessionRepository.instance;

  /// Logout sinkron tanpa memanggil backend; hanya untuk tes.
  void logoutForTest() => _session.logoutForTest();

  static void bindAuthApi(AuthApi api) {
    if (Get.isRegistered<AuthApi>()) Get.delete<AuthApi>(force: true);
    Get.put<AuthApi>(api, permanent: true);
  }

  static AuthStore? _instance;

  static AuthStore get instance {
    if (Get.isRegistered<AuthStore>()) {
      return Get.find<AuthStore>();
    }
    final controller = _instance ??= AuthStore._internal();
    Get.put<AuthStore>(controller, permanent: true);
    return controller;
  }

  UserProfile? get currentUser => _session.currentUser;
  set currentUser(UserProfile? value) => _session.currentUser = value;

  String? get accessToken => _session.accessToken;
  set accessToken(String? value) => _session.accessToken = value;

  String? get refreshToken => _session.refreshToken;
  set refreshToken(String? value) => _session.refreshToken = value;

  bool get isLoading => _session.isLoading;
  set isLoading(bool value) => _session.isLoading = value;

  bool get isLoggedIn => _session.isLoggedIn;
  bool get isAuthenticatedWithServer => _session.isAuthenticatedWithServer;
  bool get isAdmin => _session.isAdmin;

  String get displayName => _session.displayName;
  String get displayIdentity => _session.displayIdentity;
  String get displayEmail => _session.displayEmail;

  /// Restores the stored session through the single owner.
  Future<void> loadSession() => _session.restore();

  Future<UserProfile> login(String identity, String password) async {
    final user = await _session.login(identity, password);
    await MockDataStore.instance.syncFromServer();
    return user;
  }

  Future<UserProfile> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) async {
    final user = await _session.register(
      name: name,
      identityNumber: identityNumber,
      email: email,
      password: password,
      role: role,
    );
    await MockDataStore.instance.syncFromServer();
    return user;
  }

  Future<void> refreshProfile() => _session.refreshProfile();

  Future<void> updateNotificationsEnabled(bool enabled) =>
      _session.updateNotificationsEnabled(enabled);

  Future<void> logout() async {
    await _session.logout();
    await MockDataStore.instance.clear();
  }
}
