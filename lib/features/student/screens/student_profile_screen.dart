// PIC: Farrel - Student Profile Screen - FR-20

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/routes/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/auth_store.dart';
import '../../shared/widgets/profile_widgets.dart';

class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({super.key});

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  bool _notificationsEnabled = true;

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
      await AuthStore.instance.logout();
      Get.offAllNamed(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<AuthStore>(
      init: AuthStore.instance,
      builder: (auth) {
        final user = auth.currentUser;
        final name = user?.name ?? '';
        final email = user?.email ?? '';
        final nim = user?.identityNumber ?? '';
        final program = user?.program ?? '-';
        final initials = user?.initials ?? 'SG';
        final notificationsEnabled =
            user?.notificationsEnabled ?? _notificationsEnabled;
        final used = user?.monthlyQuotaUsed ?? 0;
        final limit = user?.monthlyQuotaLimit ?? 10;
        final remaining = user?.monthlyQuotaRemaining ?? 10;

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
                    onChanged: (value) {
                      setState(() => _notificationsEnabled = value);
                      AuthStore.instance.updateNotificationsEnabled(value);
                    },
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
    );
  }

  Widget _buildQuotaCard({
    required int used,
    required int limit,
    required int remaining,
  }) {
    final progress = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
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
      ),
    );
  }
}
