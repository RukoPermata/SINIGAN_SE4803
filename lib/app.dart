import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'config/routes/app_pages.dart';
import 'config/routes/app_routes.dart';
import 'config/theme/app_theme.dart';
import 'core/resource/bootstrap.dart';
import 'core/resource/dependency_injection.dart';
import 'feature/auth/controllers/auth_store.dart';
import 'feature/auth/data/auth_service.dart';
import 'feature/shared/data/api_ports.dart';

class SiniGanApp extends StatefulWidget {
  const SiniGanApp({
    super.key,
    this.authApi,
    this.dataApi,
    this.loadStores = true,
    this.preloaded = false,
  });

  final AuthApi? authApi;
  final DataApi? dataApi;

  /// False for widget tests that mount the app synchronously.
  final bool loadStores;

  /// True when the caller already ran [AppBootstrap.run]. A freshly mounted
  /// app then builds its routes synchronously instead of waiting a frame.
  final bool preloaded;

  @override
  State<SiniGanApp> createState() => _SiniGanAppState();
}

class _SiniGanAppState extends State<SiniGanApp> {
  /// One key per app instance so each mount owns its own navigator.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>(
    debugLabel: 'sini_gan',
  );

  /// Runs the bootstrap once per app instance, before the first frame.
  Future<void>? _booted;
  Future<void> _bootstrap() => _booted ??= AppBootstrap(
    authApi: widget.authApi,
    dataApi: widget.dataApi,
    loadSession: widget.loadStores,
    syncOnStart: widget.loadStores,
  ).run().catchError((_) {});

  @override
  Widget build(BuildContext context) {
    final initialRoute = AuthStore.instance.isLoggedIn
        ? (AuthStore.instance.isAdmin
              ? AppRoutes.adminDashboard
              : AppRoutes.studentHome)
        : AppRoutes.login;

    if (widget.loadStores && !widget.preloaded) {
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
      initialBinding: DependencyInjection(),
      getPages: AppPages.pages,
    );
  }
}
