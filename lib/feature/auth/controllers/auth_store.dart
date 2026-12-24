import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/network/api_client.dart';
import '../../shared/data/api_ports.dart';
import '../../shared/data/mock_data_store.dart';
import '../../shared/data/repositories/session_repository.dart';
import '../data/auth_service.dart';
import '../../shared/data/models/user_profile.dart';

class AuthStore extends GetxController {
  AuthStore._internal() {
    registerProductionServices();
    if (Get.find<AuthApi>() is ApiClientAuthApi) {
      ApiClient.instance.onTokensRefreshed = (access, refresh) async {
        final session = ApiClient.instance.sessionGeneration;
        await _persistTokens(
          access: access,
          refresh: refresh,
          session: session,
        );
        if (!SessionRepository.isCurrent(session)) return;
        accessToken = access;
        refreshToken = refresh;
      };
    }
  }

  AuthApi get _api => Get.find<AuthApi>();

  /// Mengganti operasi autentikasi (dipakai tes sebelum store disentuh).
  /// Logout sinkron tanpa memanggil backend; hanya untuk tes.
  void logoutForTest() {
    currentUser = null;
    accessToken = null;
    refreshToken = null;
    isLoading = false;
    update();
  }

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

  static const String _kAccessToken = 'sg_access_token';
  static const String _kRefreshToken = 'sg_refresh_token';
  static const String _kUserProfile = 'sg_user_profile';

  UserProfile? currentUser;
  String? accessToken;
  String? refreshToken;
  bool isLoading = false;

  bool get isLoggedIn => currentUser != null;
  bool get isAuthenticatedWithServer =>
      accessToken != null && accessToken!.isNotEmpty;
  bool get isAdmin => currentUser?.isAdmin ?? false;

  String get displayName => currentUser?.name ?? '';
  String get displayIdentity => currentUser?.identityNumber ?? '';
  String get displayEmail => currentUser?.email ?? '';

  Future<void> loadSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      accessToken = prefs.getString(_kAccessToken);
      refreshToken = prefs.getString(_kRefreshToken);
      final rawUser = prefs.getString(_kUserProfile);
      if (rawUser != null && rawUser.isNotEmpty) {
        currentUser = UserProfile.fromJson(
          jsonDecode(rawUser) as Map<String, dynamic>,
        );
      }

      if (isAuthenticatedWithServer) {
        if (!Get.isRegistered<AuthApi>() || _api is ApiClientAuthApi) {
          ApiClient.instance.setTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
          );
        }
        // Refresh profile in background; ignore if offline
        refreshProfile().catchError((_) {});
      }
      update();
    } catch (_) {
      // SharedPreferences unavailable in widget tests
    }
  }

  Future<UserProfile> login(String identity, String password) async {
    isLoading = true;
    update();
    try {
      final data = await _api.login(identity, password);
      await _applyAuthResponse(data);
      await MockDataStore.instance.syncFromServer();
      await refreshProfile().catchError((_) {});
      return currentUser!;
    } finally {
      isLoading = false;
      update();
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
    update();
    try {
      final data = await _api.register(
        name: name,
        identityNumber: identityNumber,
        email: email,
        password: password,
        role: role,
      );
      await _applyAuthResponse(data);
      await MockDataStore.instance.syncFromServer();
      return currentUser!;
    } finally {
      isLoading = false;
      update();
    }
  }

  Future<void> refreshProfile() async {
    if (!isAuthenticatedWithServer) return;
    final profile = await _api.getMe();
    currentUser = profile;
    await _persistUser();
    update();
  }

  Future<void> updateNotificationsEnabled(bool enabled) async {
    if (currentUser == null) return;
    currentUser = currentUser!.copyWith(notificationsEnabled: enabled);
    await _persistUser();
    update();
    if (isAuthenticatedWithServer) {
      try {
        await _api.updatePreferences(enabled);
      } catch (_) {}
    }
  }

  Future<void> logout() async {
    final hadServerSession = isAuthenticatedWithServer;
    final capturedAccess = accessToken;
    final capturedRefresh = refreshToken;

    // Invalidate locally before any remote call so in-flight work is discarded.
    ApiClient.instance.clearTokens();
    currentUser = null;
    accessToken = null;
    refreshToken = null;
    update();
    SessionRepository.invalidateScopes();
    if (hadServerSession) {
      unawaited(
        _api
            .logout(capturedRefresh ?? '', accessToken: capturedAccess)
            .catchError((_) {}),
      );
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kAccessToken);
      await prefs.remove(_kRefreshToken);
      await prefs.remove(_kUserProfile);
    } catch (_) {}
    await MockDataStore.instance.clear();
  }

  Future<void> _applyAuthResponse(Map<String, dynamic> data) async {
    accessToken = data['accessToken'] as String?;
    refreshToken = data['refreshToken'] as String?;
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    ApiClient.instance.setTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    await _persistTokens();
    await _persistUser();
  }

  Future<void> _persistTokens({
    String? access,
    String? refresh,
    int? session,
  }) async {
    final origin = session ?? ApiClient.instance.sessionGeneration;
    final accessValue = access ?? accessToken;
    final refreshValue = refresh ?? refreshToken;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!SessionRepository.isCurrent(origin)) return;
      if (accessValue != null) {
        await prefs.setString(_kAccessToken, accessValue);
      }
      if (!SessionRepository.isCurrent(origin)) return;
      if (refreshValue != null) {
        await prefs.setString(_kRefreshToken, refreshValue);
      }
    } catch (_) {}
  }

  Future<void> _persistUser() async {
    if (currentUser == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kUserProfile, jsonEncode(currentUser!.toJson()));
    } catch (_) {}
  }
}
