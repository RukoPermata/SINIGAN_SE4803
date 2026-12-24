import '../../feature/auth/controllers/auth_store.dart';
import '../../feature/auth/data/auth_service.dart';
import '../../feature/shared/data/api_ports.dart';
import '../../feature/shared/data/mock_data_store.dart';

/// Single entry point that wires the stores for an app instance.
///
/// Production registers the ApiClient adapters via
/// [registerProductionServices]; widget tests pass fakes so routing and
/// startup logic run without touching the network or [SharedPreferences].
class AppBootstrap {
  const AppBootstrap({
    this.authApi,
    this.dataApi,
    this.loadSession = true,
    this.syncOnStart = true,
    this.preferInjected = false,
  });

  final AuthApi? authApi;
  final DataApi? dataApi;
  final bool loadSession;
  final bool syncOnStart;

  /// When true, the injected APIs replace any already registered ones.
  final bool preferInjected;

  /// Registers the injected APIs, loads cached session/data and triggers a
  /// background sync when already authenticated. Never throws.
  Future<void> run() async {
    registerProductionServices(force: preferInjected);
    if (authApi != null) AuthStore.bindAuthApi(authApi!);
    if (dataApi != null) MockDataStore.bindDataApi(dataApi!);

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
