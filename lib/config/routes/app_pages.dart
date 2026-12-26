import 'package:get/get.dart';

import '../../feature/auth/bindings/auth_binding.dart';
import '../../feature/auth/views/login_screen.dart';
import '../../feature/auth/views/register_screen.dart';
import '../../feature/dashboard/views/admin_dashboard_screen.dart';
import '../../feature/dashboard/views/student_home_screen.dart';
import 'app_routes.dart';

/// Route table for the app shell and auth flow.
///
/// Each route registers its own ViewModel through a [Bindings] class, so the
/// screen resolves it with `Get.find<T>()` and GetX disposes it when the route
/// is popped.
class AppPages {
  const AppPages._();

  static final List<GetPage<dynamic>> pages = [
    GetPage(
      name: AppRoutes.login,
      page: () => const LoginScreen(),
      binding: AuthBinding.loginBinding(),
    ),
    GetPage(
      name: AppRoutes.register,
      page: () => const RegisterScreen(),
      binding: AuthBinding.registerBinding(),
    ),
    GetPage(name: AppRoutes.studentHome, page: () => const StudentHomeScreen()),
    GetPage(
      name: AppRoutes.adminDashboard,
      page: () => const AdminDashboardScreen(),
    ),
  ];
}
