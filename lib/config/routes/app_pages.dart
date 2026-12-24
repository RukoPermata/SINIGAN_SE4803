import 'package:get/get.dart';

import '../../feature/admin/views/admin_dashboard_screen.dart';
import '../../feature/auth/bindings/auth_binding.dart';
import '../../feature/auth/views/login_screen.dart';
import '../../feature/auth/views/register_screen.dart';
import '../../feature/student/views/student_home_screen.dart';
import 'app_routes.dart';

/// Route table for the app shell and auth flow.
class AppPages {
  const AppPages._();

  static final List<GetPage<dynamic>> pages = [
    GetPage(
      name: AppRoutes.login,
      page: () => LoginScreen(viewModel: AuthBinding.loginController()),
    ),
    GetPage(
      name: AppRoutes.register,
      page: () => RegisterScreen(viewModel: AuthBinding.registerController()),
    ),
    GetPage(
      name: AppRoutes.studentHome,
      page: () => const StudentHomeScreen(),
    ),
    GetPage(
      name: AppRoutes.adminDashboard,
      page: () => const AdminDashboardScreen(),
    ),
  ];
}
