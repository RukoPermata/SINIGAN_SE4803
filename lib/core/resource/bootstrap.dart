import '../../config/routes/app_routes.dart';
import '../../feature/auth/controllers/auth_store.dart';
import '../../feature/auth/data/auth_service.dart';
import '../../data/api_ports.dart';
import '../../data/mock_data_store.dart';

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
    this.preferInjected = false,
  });

  final AuthApi? authApi;
  final DataApi? dataApi;
  final bool loadSession;

  /// When true, the injected APIs replace any already registered ones.
  final bool preferInjected;

  /// Registers the injected APIs, loads cached session/data and lets the
  /// session event trigger a background sync when already authenticated.
  /// Never throws.
  Future<void> run() async {
    registerProductionServices(force: preferInjected);
    if (authApi != null) AuthStore.bindAuthApi(authApi!);
    if (dataApi != null) MockDataStore.bindDataApi(dataApi!);

    // Touch the stores so their internal wiring (token callbacks) runs once.
    final auth = AuthStore.instance;
    final data = MockDataStore.instance;
    if (loadSession) {
      // Local cache loads before the session event can start a server sync.
      await data.load();
      await auth.loadSession();
    }
  }
}

/// The one bootstrap entry for production and direct app mounts: wires the
/// stores, restores the session and resolves the initial route before the
/// first frame, so routing never reads a store that is still loading.
Future<String> bootstrapApp({
  AuthApi? authApi,
  DataApi? dataApi,
  bool loadSession = true,
  bool preferInjected = false,
}) async {
  try {
    await AppBootstrap(
      authApi: authApi,
      dataApi: dataApi,
      loadSession: loadSession,
      preferInjected: preferInjected,
    ).run();
  } catch (_) {}
  return resolveInitialRoute();
}

/// Route for the first screen, based on the session restored by bootstrap.
String resolveInitialRoute() {
  final auth = AuthStore.instance;
  if (!auth.isLoggedIn) return AppRoutes.login;
  return auth.isAdmin ? AppRoutes.adminDashboard : AppRoutes.studentHome;
}
