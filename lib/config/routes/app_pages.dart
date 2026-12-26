import 'package:get/get.dart';

import '../../feature/auth/views/login_screen.dart';
import '../../feature/auth/views/register_screen.dart';
import '../../feature/dashboard/views/admin_dashboard_screen.dart';
import '../../feature/dashboard/views/student_home_screen.dart';
import 'app_routes.dart';

/// Route table for the app shell and auth flow.
///
/// The shell routes register their tab ViewModels in the GetX container. The
/// auth routes build one ViewModel per screen instance through
/// [AuthBinding] and pass it to the screen, which owns and disposes it.
class AppPages {
  const AppPages._();

  static final List<GetPage<dynamic>> pages = [
    GetPage(name: AppRoutes.login, page: () => const LoginScreen()),
    GetPage(name: AppRoutes.register, page: () => const RegisterScreen()),
    GetPage(name: AppRoutes.studentHome, page: () => const StudentHomeScreen()),
    GetPage(
      name: AppRoutes.adminDashboard,
      page: () => const AdminDashboardScreen(),
    ),
  ];
}
