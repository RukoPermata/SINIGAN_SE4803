import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme/app_colors.dart';
import '../../dashboard/controllers/admin_dashboard_controller.dart';
import '../../dashboard/views/admin_dashboard_tab.dart';
import '../../profile/views/admin_profile_screen.dart';
import '../../bookings/bindings/booking_binding.dart';
import '../../bookings/controllers/booking_queue_controller.dart';
import '../../bookings/views/booking_requests_screen.dart';
import '../../inspections/views/room_condition_screen.dart';
import '../../schedules/views/schedule_management_screen.dart';
import '../../bookings/views/booking_history_screen.dart';
import '../../rooms/views/room_catalog_screen.dart';
import '../../dashboard/views/student_home_tab.dart';
import '../../profile/bindings/profile_binding.dart';
import '../../profile/views/student_profile_screen.dart';
import '../../profile/controllers/student_profile_view_model.dart';

/// Peran pengguna untuk menentukan daftar tab navigasi yang ditampilkan.
enum UserRole { student, admin }

/// Satu tab navigasi: label, ikon, halaman, dan peran yang diizinkan.
class NavDestination {
  const NavDestination({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.page,
    required this.roles,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;

  /// Pembangun halaman untuk tab ini.
  final Widget Function() page;

  /// Peran yang boleh melihat tab ini.
  final Set<UserRole> roles;
}

/// Satu sumber kebenaran (single source of truth) untuk seluruh tab navigasi.
///
/// Tab dan halaman dideklarasikan sekali di sini sehingga daftar navigasi dan
/// daftar halaman tidak mungkin "bergeser" satu sama lain. [forRole] berperan
/// sebagai *user checker*: menyaring tab sesuai peran pengguna yang aktif.
class AppNavigation {
  AppNavigation._();

  static final List<NavDestination> _destinations = [
    // ===== Mahasiswa =====
    NavDestination(
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      roles: const {UserRole.student},
      page: () => const StudentHomeTab(),
    ),
    NavDestination(
      label: 'Explore',
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
      roles: const {UserRole.student},
      page: () => const RoomCatalogScreen(),
    ),
    NavDestination(
      label: 'Bookings',
      icon: Icons.calendar_month_outlined,
      activeIcon: Icons.calendar_month_rounded,
      roles: const {UserRole.student},
      page: () => const BookingHistoryScreen(),
    ),
    NavDestination(
      label: 'Profile',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      roles: const {UserRole.student},
      page: () => StudentProfileScreen(viewModel: ProfileBinding.controller()),
    ),

    // ===== Admin / Pengelola =====
    NavDestination(
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      activeIcon: Icons.dashboard_rounded,
      roles: const {UserRole.admin},
      page: () => const AdminDashboardTab(),
    ),
    NavDestination(
      label: 'Schedule',
      icon: Icons.calendar_month_outlined,
      activeIcon: Icons.calendar_month_rounded,
      roles: const {UserRole.admin},
      page: () => const ScheduleManagementScreen(),
    ),
    NavDestination(
      label: 'Requests',
      icon: Icons.assignment_outlined,
      activeIcon: Icons.assignment_rounded,
      roles: const {UserRole.admin},
      page: () => const BookingRequestsScreen(),
    ),
    NavDestination(
      label: 'Condition',
      icon: Icons.fact_check_outlined,
      activeIcon: Icons.fact_check_rounded,
      roles: const {UserRole.admin},
      page: () => const RoomConditionScreen(),
    ),
    NavDestination(
      label: 'Profile',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      roles: const {UserRole.admin},
      page: () => const AdminProfileScreen(),
    ),
  ];

  /// *User checker*: kembalikan tab yang boleh dilihat oleh [role].
  static List<NavDestination> forRole(UserRole role) =>
      _destinations.where((d) => d.roles.contains(role)).toList();
}

/// Memberi akses ke fungsi pindah tab dari dalam sebuah halaman tab.
class AppShellScope extends InheritedWidget {
  const AppShellScope({
    super.key,
    required this.role,
    required this.selectTab,
    required super.child,
  });

  final UserRole role;

  /// Pindah ke tab berdasarkan [NavDestination.label].
  final ValueChanged<String> selectTab;

  static AppShellScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppShellScope>();
    assert(scope != null, 'AppShellScope tidak ditemukan pada context.');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppShellScope oldWidget) => role != oldWidget.role;
}

/// Shell bersama untuk peran Mahasiswa maupun Admin.
///
/// Membangun `IndexedStack` halaman dan `BottomNav` dari daftar destinasi yang
/// sama ([AppNavigation.forRole]) sehingga tidak ada duplikasi maupun pergeseran.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.role,
    this.studentProfileViewModel,
    this.bookingQueueViewModel,
    this.adminDashboardViewModel,
  });

  final UserRole role;

  /// Injected student profile VM; defaults to the production binding.
  final StudentProfileViewModel? studentProfileViewModel;

  /// Injected admin booking queue VM; defaults to the production binding.
  final BookingQueueController? bookingQueueViewModel;

  /// Injected admin dashboard VM; defaults to the production binding.
  final AdminDashboardController? adminDashboardViewModel;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _currentIndex = 0;
  late final List<NavDestination> _destinations = AppNavigation.forRole(
    widget.role,
  );

  void _selectIndex(int index) {
    if (index < 0 || index >= _destinations.length || index == _currentIndex) {
      return;
    }
    setState(() => _currentIndex = index);
  }

  void _selectByLabel(String label) {
    final index = _destinations.indexWhere((d) => d.label == label);
    if (index != -1) _selectIndex(index);
  }

  StudentProfileViewModel? _profileViewModel;
  BookingQueueController? _bookingQueueViewModel;
  AdminDashboardController? _dashboardViewModel;

  @override
  void initState() {
    super.initState();
    if (widget.role == UserRole.student) {
      _profileViewModel =
          widget.studentProfileViewModel ?? ProfileBinding.controller();
    } else {
      _bookingQueueViewModel =
          widget.bookingQueueViewModel ?? BookingBinding.queueController();
      _dashboardViewModel =
          widget.adminDashboardViewModel ??
          BookingBinding.dashboardController();
    }
  }

  void _handleBack() {
    // Nested pages first, then the first tab, then exit without signing out.
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
      return;
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: AppShellScope(
        role: widget.role,
        selectTab: _selectByLabel,
        child: Scaffold(
          body: IndexedStack(
            index: _currentIndex,
            children: [
              for (final destination in _destinations)
                if (destination.label == 'Profile' &&
                    widget.role == UserRole.student)
                  StudentProfileScreen(viewModel: _profileViewModel!)
                else if (destination.label == 'Requests' &&
                    widget.role == UserRole.admin)
                  BookingRequestsScreen(viewModel: _bookingQueueViewModel)
                else if (destination.label == 'Dashboard' &&
                    widget.role == UserRole.admin)
                  AdminDashboardTab(viewModel: _dashboardViewModel)
                else
                  destination.page(),
            ],
          ),
          bottomNavigationBar: BottomNav(
            destinations: _destinations,
            currentIndex: _currentIndex,
            onTap: _selectIndex,
          ),
        ),
      ),
    );
  }
}

/// Navigasi bawah yang dirender dari daftar [NavDestination].
class BottomNav extends StatelessWidget {
  const BottomNav({
    super.key,
    required this.destinations,
    required this.currentIndex,
    required this.onTap,
  });

  final List<NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            children: List.generate(destinations.length, (index) {
              final item = destinations[index];
              final isSelected = currentIndex == index;

              return Expanded(
                child: InkWell(
                  onTap: () => onTap(index),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isSelected ? item.activeIcon : item.icon,
                        size: 24,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
