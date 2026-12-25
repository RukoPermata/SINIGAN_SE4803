import '../../config/routes/app_routes.dart';
import '../../data/api_ports.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/room_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../data/repositories/session_repository.dart';
import '../../data/repositories/sync_coordinator.dart';
import '../../feature/auth/data/auth_service.dart';

/// Single entry point that wires the repositories for an app instance.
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

  /// Registers the injected APIs, loads the cached catalogs and restores the
  /// session. The session event then triggers one background sync when it is
  /// already authenticated. Never throws.
  Future<void> run() async {
    registerProductionServices(force: preferInjected);
    if (authApi != null) bindAuthApi(authApi!);
    if (dataApi != null) registerDataApi(dataApi!);

    // Touch the owners so their internal wiring (token and session callbacks)
    // runs once.
    final session = SessionRepository.instance;
    SyncCoordinator.instance;
    if (loadSession) {
      // Local caches load before the session event can start a server sync.
      await RoomRepository.instance.load();
      await ScheduleRepository.instance.load();
      await BookingRepository.instance.load();
      await session.restore();
    }
  }
}

/// The one bootstrap entry for production and direct app mounts: wires the
/// repositories, restores the session and resolves the initial route before
/// the first frame, so routing never reads an owner that is still loading.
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
  final session = SessionRepository.instance;
  if (!session.isLoggedIn) return AppRoutes.login;
  return session.isAdmin ? AppRoutes.adminDashboard : AppRoutes.studentHome;
}
