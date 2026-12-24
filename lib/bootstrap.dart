import 'package:get/get.dart';

import 'data/api_ports.dart';
import 'data/auth_store.dart';
import 'data/mock_data_store.dart';

/// Single entry point that wires the stores for an app instance.
///
/// Production passes the defaults ([ApiClientAuthApi] / [ApiClientDataApi]).
/// Widget tests pass fakes, so routing and startup logic can be exercised
/// without touching the network or [SharedPreferences].
class AppBootstrap {
  const AppBootstrap({
    this.authApi = const ApiClientAuthApi(),
    this.dataApi = const ApiClientDataApi(),
    this.loadSession = true,
    this.syncOnStart = true,
    this.preferInjected = false,
  });

  final AuthApi authApi;
  final DataApi dataApi;
  final bool loadSession;
  final bool syncOnStart;

  /// When true, the injected APIs replace any already registered ones.
  final bool preferInjected;

  /// Registers the injected APIs, loads cached session/data and triggers a
  /// background sync when already authenticated. Never throws.
  Future<void> run() async {
    registerProductionServices();
    if (preferInjected) {
      if (Get.isRegistered<AuthApi>()) Get.delete<AuthApi>(force: true);
      if (Get.isRegistered<DataApi>()) Get.delete<DataApi>(force: true);
    }
    if (!Get.isRegistered<AuthApi>()) {
      Get.put<AuthApi>(authApi, permanent: true);
    }
    if (!Get.isRegistered<DataApi>()) {
      Get.put<DataApi>(dataApi, permanent: true);
    }

    // Touch the stores so their internal wiring (token callbacks) runs once.
    final auth = AuthStore.instance;
    final data = MockDataStore.instance;
    if (loadSession) {
      await auth.loadSession();
      await data.load();
    }
    if (syncOnStart && auth.isAuthenticatedWithServer) {
      data.syncFromServer();
    }
  }
}
