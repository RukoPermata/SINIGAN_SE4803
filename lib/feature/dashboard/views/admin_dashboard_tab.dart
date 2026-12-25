// PIC: Rayazka - Admin Dashboard Screen - FR-09

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../config/theme/app_text_styles.dart';
import '../../bookings/bindings/booking_binding.dart';
import '../../bookings/data/models/booking.dart';
import '../../bookings/views/booking_review_screen.dart';
import '../../bookings/views/widgets/booking_request_card.dart';
import '../../shared/views/app_navigation.dart';
import '../controllers/admin_dashboard_controller.dart';

/// Isi tab "Dashboard" admin (FR-09): sapaan, metrik booking, dan permohonan
/// terbaru. Semua angka berasal dari [AdminDashboardController], yang
/// menurunkan setiap hitungan dari rekaman booking yang sudah dikonfirmasi.
class AdminDashboardTab extends StatefulWidget {
  const AdminDashboardTab({super.key, this.viewModel});

  /// Injected route-local model; defaults to the production binding.
  final AdminDashboardController? viewModel;

  @override
  State<AdminDashboardTab> createState() => _AdminDashboardTabState();
}

class _AdminDashboardTabState extends State<AdminDashboardTab> {
  late final AdminDashboardController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller = widget.viewModel ?? BookingBinding.dashboardController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  /// Membuka detail booking ketika kartu pada dashboard ditekan.
  Future<void> _openBookingDetail(Booking booking) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BookingReviewScreen(bookingId: booking.id),
      ),
    );
    // A confirmed decision is published by the repository, so the counts are
    // already re-derived; a refused one never changes them.
  }

  void _openBookingRequests() =>
      AppShellScope.of(context).selectTab('Requests');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Dashboard'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            onPressed: () => _controller.reload(),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh dashboard',
          ),
        ],
      ),
      body: GetBuilder<AdminDashboardController>(
        key: ObjectKey(_controller),
        init: _controller,
        global: false,
        builder: (controller) => _buildDashboardContent(controller),
      ),
    );
  }

  Widget _buildDashboardContent(AdminDashboardController controller) {
    final recentPendingBookings = controller.recentPendingBookings;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        _buildWelcomeSection(),
        if (controller.refreshFailed) _buildRefreshFailed(controller),
        if (controller.failed) _buildFailed(controller),
        const SizedBox(height: 24),
        _buildMetricGrid(
          totalBookings: controller.totalBookings,
          pendingBookings: controller.pendingCount,
          approvedBookings: controller.approvedCount,
          rejectedBookings: controller.rejectedCount,
          approvedToday: controller.approvedTodayCount,
        ),
        const SizedBox(height: 28),
        _buildPendingHeader(pendingCount: controller.pendingCount),
        const SizedBox(height: 12),
        if (recentPendingBookings.isEmpty)
          _buildNoPendingBooking()
        else
          ...recentPendingBookings.map(
            (booking) => BookingRequestCard(
              booking: booking,
              onTap: () => _openBookingDetail(booking),
            ),
          ),
      ],
    );
  }

  Widget _buildRefreshFailed(AdminDashboardController controller) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Refresh failed. Showing last confirmed counts.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(
            onPressed: () => controller.reload(),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildFailed(AdminDashboardController controller) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Counts could not be loaded.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(
            onPressed: () => controller.reload(),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  /// Header sambutan pada dashboard.
  Widget _buildWelcomeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Welcome, Admin', style: AppTextStyles.pageTitle),
        const SizedBox(height: 8),
        Text(
          'Monitor and manage campus room booking activity.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  /// Membuat grid metrik booking.
  Widget _buildMetricGrid({
    required int totalBookings,
    required int pendingBookings,
    required int approvedBookings,
    required int rejectedBookings,
    required int approvedToday,
  }) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.45,
      children: [
        _MetricCard(
          title: 'Total',
          value: totalBookings.toString(),
          icon: Icons.assignment_outlined,
          color: AppColors.primary,
          backgroundColor: AppColors.lavender,
        ),
        _MetricCard(
          title: 'Pending',
          value: pendingBookings.toString(),
          icon: Icons.hourglass_empty,
          color: AppColors.warning,
          backgroundColor: AppColors.warningLight,
        ),
        _MetricCard(
          title: 'Approved',
          value: approvedBookings.toString(),
          icon: Icons.check_circle_outline,
          color: AppColors.success,
          backgroundColor: AppColors.successLight,
        ),
        _MetricCard(
          title: 'Rejected',
          value: rejectedBookings.toString(),
          icon: Icons.cancel_outlined,
          color: AppColors.error,
          backgroundColor: AppColors.errorLight,
        ),
        _MetricCard(
          title: 'Today',
          value: approvedToday.toString(),
          icon: Icons.today_outlined,
          color: AppColors.primary,
          backgroundColor: AppColors.lavender,
        ),
      ],
    );
  }

  /// Header bagian permohonan yang masih menunggu.
  Widget _buildPendingHeader({required int pendingCount}) {
    return Row(
      children: [
        const Expanded(
          child: Text('Pending Requests', style: AppTextStyles.sectionTitle),
        ),
        TextButton(
          onPressed: _openBookingRequests,
          child: Text('View All${pendingCount > 0 ? ' ($pendingCount)' : ''}'),
        ),
      ],
    );
  }

  /// Tampilan ketika tidak ada booking pending.
  Widget _buildNoPendingBooking() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: AppColors.success.withValues(alpha: 0.8),
          ),
          const SizedBox(height: 12),
          const Text(
            'No pending requests.',
            textAlign: TextAlign.center,
            style: AppTextStyles.cardTitle,
          ),
          const SizedBox(height: 6),
          Text(
            'All requests have been processed.',
            textAlign: TextAlign.center,
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }
}

/// Widget kartu metrik dashboard.
class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.backgroundColor,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 28),
              SizedBox(width: 16),
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Column(
            children: [
              Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
            ],
          ),
        ],
      ),
    );
  }
}
