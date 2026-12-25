// PIC: Farrel - Student Profile Screen - FR-20

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/routes/app_routes.dart';
import '../../../config/theme/app_colors.dart';
import '../../../data/repositories/session_repository.dart';
import '../../shared/views/widgets/profile_widgets.dart';
import '../controllers/student_profile_view_model.dart';

class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({super.key, required this.viewModel});

  final StudentProfileViewModel viewModel;

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  @override
  void initState() {
    super.initState();
    widget.viewModel.load();
  }

  Future<void> _logout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      await SessionRepository.instance.logout();
      Get.offAllNamed(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<SessionRepository>(
      init: SessionRepository.instance,
      builder: (auth) => GetBuilder<StudentProfileViewModel>(
        init: widget.viewModel,
        global: false,
        builder: (vm) {
          final user = vm.profile ?? auth.currentUser;
          final name = user?.name ?? '';
          final email = user?.email ?? '';
          final nim = user?.identityNumber ?? '';
          final program = user?.program ?? '-';
          final initials = user?.initials ?? 'SG';
          final notificationsEnabled = user?.notificationsEnabled ?? false;
          final quota = user?.quota;
          final used = quota?.used;
          final limit = quota?.limit;
          final remaining = quota?.remaining;

          return Scaffold(
            backgroundColor: AppColors.background,
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'My Profile',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Manage your account and preferences.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 28),
                    ProfileIdentityCard(
                      avatar: Text(
                        initials,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      name: name,
                      subtitle: email,
                      infoRows: [
                        ProfileInfoRow(
                          icon: Icons.badge_outlined,
                          label: 'Student ID',
                          value: nim,
                        ),
                        ProfileInfoRow(
                          icon: Icons.school_outlined,
                          label: 'Program',
                          value: program,
                        ),
                        const ProfileInfoRow(
                          icon: Icons.verified_user_outlined,
                          label: 'Status',
                          value: 'Active Student',
                          valueColor: AppColors.success,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _buildQuotaCard(
                      used: used,
                      limit: limit,
                      remaining: remaining,
                    ),
                    const SizedBox(height: 28),
                    const ProfileSectionTitle('Settings'),
                    const SizedBox(height: 12),
                    ProfileSwitchTile(
                      icon: Icons.notifications_active_outlined,
                      title: 'Booking Notifications',
                      subtitle: 'Receive updates about your reservations',
                      value: notificationsEnabled,
                      onChanged: vm.isSaving
                          ? (_) {}
                          : (value) => _savePreference(vm, value),
                    ),
                    const SizedBox(height: 12),
                    ProfileMenuTile(
                      icon: Icons.language_outlined,
                      title: 'Language',
                      subtitle: 'English',
                      onTap: () {},
                    ),
                    const SizedBox(height: 28),
                    const ProfileSectionTitle('Account'),
                    const SizedBox(height: 12),
                    ProfileLogoutTile(onTap: _logout),
                    const SizedBox(height: 20),
                    const Center(
                      child: Text(
                        'SINI-GAN • Campus Room Booking',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _savePreference(StudentProfileViewModel vm, bool value) async {
    final ok = await vm.setNotificationsEnabled(value);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Preference was not saved. Try again.')),
        );
    }
  }

  Widget _buildQuotaCard({
    required int? used,
    required int? limit,
    required int? remaining,
  }) {
    final known = used != null && limit != null && remaining != null;
    final progress = known && limit > 0 ? (used / limit).clamp(0.0, 1.0) : null;
    return ProfileCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Monthly Booking Quota',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          if (!known)
            const Text(
              'Quota unavailable',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$used',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5, left: 5),
                  child: Text(
                    'of $limit bookings used',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: AppColors.lavender,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$remaining bookings remaining this month',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
