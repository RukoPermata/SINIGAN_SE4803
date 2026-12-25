import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../core/resource/widgets/status_badge.dart';
import '../bindings/booking_binding.dart';
import '../controllers/booking_history_controller.dart';
import '../data/models/booking.dart';

/// Riwayat peminjaman mahasiswa beserta alasan penolakan (FR-08, FR-15).
///
/// Reads only the signed-in account's confirmed bookings from
/// [BookingHistoryController]; the screen renders, it does not query.
class BookingHistoryScreen extends StatefulWidget {
  const BookingHistoryScreen({super.key, this.viewModel});

  /// Injected route-local model; defaults to the production binding.
  final BookingHistoryController? viewModel;

  @override
  State<BookingHistoryScreen> createState() => _BookingHistoryScreenState();
}

class _BookingHistoryScreenState extends State<BookingHistoryScreen> {
  late final BookingHistoryController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller = widget.viewModel ?? BookingBinding.historyController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<BookingHistoryController>(
      key: ObjectKey(_controller),
      init: _controller,
      global: false,
      builder: (controller) => Scaffold(
        appBar: AppBar(
          title: const Text('Booking History'),
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              onPressed: controller.reload,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh history',
            ),
          ],
        ),
        body: Column(
          children: [
            _buildFilters(controller),
            if (controller.hasPendingSubmission)
              _buildPendingRecovery(controller),
            if (controller.refreshFailed)
              _buildRefreshFailed(controller)
            else if (controller.state == BookingHistoryState.stale &&
                controller.allBookings.isNotEmpty)
              _buildStale(controller),
            Expanded(child: _buildBody(controller)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BookingHistoryController controller) {
    switch (controller.state) {
      case BookingHistoryState.failed:
        return _buildMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could Not Load History',
          message: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: controller.reload,
        );
      case BookingHistoryState.stale:
        if (controller.allBookings.isNotEmpty) return _buildList(controller);
        return _buildMessage(
          icon: Icons.sync_problem_outlined,
          title: 'History Not Confirmed Yet',
          message: 'Refresh to confirm your latest bookings.',
          actionLabel: 'Refresh',
          onAction: controller.reload,
        );
      case BookingHistoryState.empty:
        return _buildEmpty(controller);
      case BookingHistoryState.ready:
        return _buildList(controller);
    }
  }

  /// Offers an explicit same-key recovery for an unresolved submission.
  ///
  /// Shown even when the list is empty or the room no longer accepts new
  /// bookings: the stored input is re-sent with its original key, so a lost
  /// reply becomes one booking. Nothing is sent until the button is pressed.
  Widget _buildPendingRecovery(BookingHistoryController controller) {
    final pending = controller.pendingSubmission!;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.sync_problem_outlined,
                size: 18,
                color: AppColors.warning,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'A booking submission could not be confirmed. Retry it '
                  'without creating a duplicate: ${pending.date}, '
                  '${pending.startTime}-${pending.endTime}.',
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          if (controller.recoveryError != null) ...[
            const SizedBox(height: 6),
            Text(
              controller.recoveryError!,
              style: const TextStyle(fontSize: 11, color: AppColors.error),
            ),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: controller.isRecovering
                    ? null
                    : controller.discardPending,
                child: const Text('Dismiss'),
              ),
              const SizedBox(width: 4),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(96, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: controller.isRecovering
                    ? null
                    : () => _recover(controller),
                child: Text(controller.isRecovering ? 'Retrying...' : 'Retry'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _recover(BookingHistoryController controller) async {
    // The repository publishes a confirmed booking, so the list rebuilds from
    // the owner. No re-read here: a stale server list must never erase the row
    // that was just confirmed.
    await controller.recoverPending();
  }

  Widget _buildRefreshFailed(BookingHistoryController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Refresh failed. Showing last confirmed history.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(onPressed: controller.reload, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildStale(BookingHistoryController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Showing saved bookings; not confirmed yet.',
              style: TextStyle(fontSize: 12, color: AppColors.warning),
            ),
          ),
          TextButton(
            onPressed: controller.reload,
            child: const Text('Refresh'),
          ),
        ],
      ),
    );
  }

  Widget _buildList(BookingHistoryController controller) {
    final bookings = controller.bookings;
    if (bookings.isEmpty) {
      // Confirmed entries exist but the filter matched none.
      return _buildMessage(
        icon: Icons.filter_alt_off_outlined,
        title: 'No Matching Bookings',
        message: 'No booking has that status.',
        actionLabel: 'Show All',
        onAction: () =>
            controller.setFilter(BookingHistoryController.allFilter),
      );
    }
    return RefreshIndicator(
      onRefresh: controller.reload,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        itemCount: bookings.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final booking = bookings[index];
          return _buildBookingCard(booking);
        },
      ),
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.textSecondary),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }

  Widget _buildFilters(BookingHistoryController controller) {
    final filters = BookingHistoryController.filters;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: filters.map((filter) {
          final selected = controller.filter == filter;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(filter),
              selected: selected,
              showCheckmark: false,
              selectedColor: AppColors.primary,
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
              side: BorderSide(
                color: selected ? AppColors.primary : AppColors.border,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              onSelected: (_) => controller.setFilter(filter),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBookingCard(Booking booking) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showDetail(booking),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      booking.roomName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  StatusBadge(status: booking.status.value),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                booking.building,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    DateTimeUtils.formatDate(booking.date),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Icon(
                    Icons.schedule,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${booking.startTime} - ${booking.endTime}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                booking.purpose,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: AppColors.textPrimary,
                ),
              ),
              if (booking.status == BookingStatus.rejected &&
                  booking.rejectionReason != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.errorLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.cancel_outlined,
                        size: 15,
                        color: AppColors.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          booking.rejectionReason!,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showDetail(Booking booking) {
    Get.bottomSheet(
      Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      booking.roomName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  StatusBadge(status: booking.status.value),
                ],
              ),
              const SizedBox(height: 16),
              _detailRow('Building', booking.building),
              _detailRow('Date', DateTimeUtils.formatDateLong(booking.date)),
              _detailRow('Time', '${booking.startTime} - ${booking.endTime}'),
              _detailRow(
                'Requester',
                '${booking.userName} (${booking.userNim})',
              ),
              _detailRow('Purpose', booking.purpose),
              if (booking.status == BookingStatus.rejected &&
                  booking.rejectionReason != null)
                _detailRow('Rejection Reason', booking.rejectionReason!),
              if (booking.inspectionStatus != 'pending')
                _detailRow(
                  'Room Inspection',
                  '${booking.inspectionStatus.toUpperCase()}${booking.inspectionNotes != null ? ' — ${booking.inspectionNotes}' : ''}',
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BookingHistoryController controller) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.event_note_outlined,
              size: 56,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 12),
            const Text(
              'No Bookings Yet',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Your booking requests will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: controller.reload,
              child: const Text('Refresh'),
            ),
          ],
        ),
      ),
    );
  }
}
