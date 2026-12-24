import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'core/routes/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'bootstrap.dart';
import 'data/api_ports.dart';
import 'data/auth_store.dart';
import 'data/mock_data_store.dart';
import 'data/repositories/session_repository.dart';
import 'features/admin/bindings/room_binding.dart';
import 'features/admin/screens/admin_dashboard_screen.dart';
import 'features/auth/bindings/auth_binding.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/register_screen.dart';
import 'features/student/screens/student_home_screen.dart';

/// Binding awal untuk mendaftarkan store data pada container dependensi GetX,
/// sehingga dapat diakses dari mana pun melalui `Get.find` atau `GetBuilder`.
class InitialBinding extends Bindings {
  @override
  void dependencies() {
    Get.put<AuthStore>(AuthStore.instance, permanent: true);
    Get.put<MockDataStore>(MockDataStore.instance, permanent: true);
    RoomBinding.register();
    SessionRepository.onInvalidated = () {
      final navigator = Get.key.currentState;
      if (navigator == null || !navigator.mounted) return;
      if (Get.currentRoute != AppRoutes.login) Get.offAllNamed(AppRoutes.login);
    };
  }
}

class SiniGanApp extends StatelessWidget {
  /// One key per app instance so each mount owns its own navigator.
  static final GlobalKey<NavigatorState> _navigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'sini_gan');
  const SiniGanApp({
    super.key,
    this.authApi = const ApiClientAuthApi(),
    this.dataApi = const ApiClientDataApi(),
    this.loadStores = true,
    this.preloaded = false,
  });

  final AuthApi authApi;
  final DataApi dataApi;

  /// False for widget tests that mount the app synchronously.
  final bool loadStores;

  /// True when the caller already ran [AppBootstrap.run]. A freshly mounted
  /// app then builds its routes synchronously instead of waiting a frame.
  final bool preloaded;

  /// Runs the bootstrap once per app instance, before the first frame.
  static Future<void>? _booted;
  Future<void> _bootstrap() => _booted ??= AppBootstrap(
    authApi: authApi,
    dataApi: dataApi,
    loadSession: loadStores,
    syncOnStart: loadStores,
  ).run().catchError((_) {});

  @override
  Widget build(BuildContext context) {
    final initialRoute = AuthStore.instance.isLoggedIn
        ? (AuthStore.instance.isAdmin
              ? AppRoutes.adminDashboard
              : AppRoutes.studentHome)
        : AppRoutes.login;

    if (loadStores && !preloaded) {
      return FutureBuilder<void>(
        future: _bootstrap(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const MaterialApp(
              debugShowCheckedModeBanner: false,
              home: SizedBox.shrink(),
            );
          }
          return _buildApp(initialRoute);
        },
      );
    }
    return _buildApp(initialRoute);
  }

  Widget _buildApp(String initialRoute) {
    return GetMaterialApp(
      navigatorKey: _navigatorKey,
      title: 'SINI-GAN',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      initialRoute: initialRoute,
      initialBinding: InitialBinding(),
      getPages: [
        GetPage(
          name: AppRoutes.login,
          page: () => LoginScreen(viewModel: AuthBinding.loginController()),
        ),
        GetPage(
          name: AppRoutes.register,
          page: () =>
              RegisterScreen(viewModel: AuthBinding.registerController()),
        ),
        GetPage(
          name: AppRoutes.studentHome,
          page: () => const StudentHomeScreen(),
        ),
        GetPage(
          name: AppRoutes.adminDashboard,
          page: () => const AdminDashboardScreen(),
        ),
      ],
    );
  }
}
