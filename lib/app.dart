import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'config/routes/app_pages.dart';
import 'config/theme/app_theme.dart';
import 'core/resource/dependency_injection.dart';

/// Root widget. [initialRoute] is resolved by `bootstrapApp` before the app
/// is mounted, so the first screen never reads a store that is still loading.
class SiniGanApp extends StatefulWidget {
  const SiniGanApp({super.key, required this.initialRoute});

  final String initialRoute;

  @override
  State<SiniGanApp> createState() => _SiniGanAppState();
}

class _SiniGanAppState extends State<SiniGanApp> {
  /// One key per app instance so each mount owns its own navigator.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>(
    debugLabel: 'sini_gan',
  );

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      navigatorKey: _navigatorKey,
      title: 'SINI-GAN',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      initialRoute: widget.initialRoute,
      initialBinding: DependencyInjection(),
      getPages: AppPages.pages,
    );
  }
}
