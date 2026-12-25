// PIC: Rayazka - Booking Requests Screen - FR-13
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../config/theme/app_text_styles.dart';
import '../../../core/helper/date_time_utils.dart';
import '../bindings/booking_binding.dart';
import '../controllers/booking_queue_controller.dart';
import '../data/models/booking.dart';
import 'booking_review_screen.dart';
import 'widgets/booking_request_card.dart';

/// Halaman daftar permohonan peminjaman untuk admin (FR-13).
///
/// Reads only the confirmed rows of the single booking owner through
/// [BookingQueueController]; the screen renders, it never queries. Filters
/// (status, room, day, inspection) survive a refresh, an empty queue is
/// distinguished from a failed read, and both offer a retry.
class BookingRequestsScreen extends StatefulWidget {
  const BookingRequestsScreen({super.key, this.viewModel});

  /// Injected route-local model; defaults to the production binding.
  final BookingQueueController? viewModel;

  @override
  State<BookingRequestsScreen> createState() => _BookingRequestsScreenState();
}

class _BookingRequestsScreenState extends State<BookingRequestsScreen> {
  late final BookingQueueController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller = widget.viewModel ?? BookingBinding.queueController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  /// BookingReviewScreen dibuka kalau kartu ditekan.
  Future<void> _openBookingDetail(Booking booking) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BookingReviewScreen(bookingId: booking.id),
      ),
    );
    // A confirmed decision is published by the repository, so the queue is
    // already rebuilt from the owner; no stale snapshot survives.
  }

  Future<void> _pickDay() async {
    final today = CampusTime.wibNow();
    final current = _controller.dateFilter;
    final picked = await showDatePicker(
      context: context,
      initialDate:
          CampusTime.parseCivilDate(current ?? '') ??
          DateTime(today.year, today.month, today.day),
      firstDate: DateTime(today.year - 1, 1, 1),
      lastDate: DateTime(today.year + 2, 12, 31),
    );
    if (picked != null) _controller.setDateFilter(picked);
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<BookingQueueController>(
      key: ObjectKey(_controller),
      init: _controller,
      global: false,
      builder: (controller) => Scaffold(
        appBar: AppBar(
          title: const Text('Booking Requests'),
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              onPressed: controller.reload,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh requests',
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPageHeader(),
            _buildStatusFilters(controller),
            _buildSecondaryFilters(controller),
            if (controller.refreshFailed) _buildRefreshFailed(controller),
            if (controller.state == BookingQueueState.stale &&
                controller.allBookings.isNotEmpty)
              _buildStale(controller),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(controller)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BookingQueueController controller) {
    switch (controller.state) {
      case BookingQueueState.failed:
        return _buildMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could Not Load Requests',
          message: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: controller.reload,
        );
      case BookingQueueState.stale:
        if (controller.allBookings.isNotEmpty) {
          return _buildBookingList(controller.bookings);
        }
        return _buildMessage(
          icon: Icons.sync_problem_outlined,
          title: 'Requests Not Confirmed Yet',
          message: 'Refresh to confirm the latest requests.',
          actionLabel: 'Refresh',
          onAction: controller.reload,
        );
      case BookingQueueState.empty:
        return _buildEmptyState(controller);
      case BookingQueueState.ready:
        if (controller.bookings.isEmpty) return _buildFilteredEmpty(controller);
        return _buildBookingList(controller.bookings);
    }
  }

  Widget _buildRefreshFailed(BookingQueueController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Refresh failed. Showing last confirmed requests.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(onPressed: controller.reload, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildStale(BookingQueueController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Showing saved requests; not confirmed yet.',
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

  /// Header singkat halaman.
  Widget _buildPageHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Text(
        'Review and manage room booking requests.',
        style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
      ),
    );
  }

  /// Membuat filter status dalam bentuk chip horizontal.
  Widget _buildStatusFilters(BookingQueueController controller) {
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          _buildFilterChip(controller, label: 'All', status: null),
          const SizedBox(width: 8),
          _buildFilterChip(
            controller,
            label: BookingStatus.pending.label,
            status: BookingStatus.pending,
          ),
          const SizedBox(width: 8),
          _buildFilterChip(
            controller,
            label: BookingStatus.approved.label,
            status: BookingStatus.approved,
          ),
          const SizedBox(width: 8),
          _buildFilterChip(
            controller,
            label: BookingStatus.rejected.label,
            status: BookingStatus.rejected,
          ),
        ],
      ),
    );
  }

  /// Room, day and inspection filters, kept across a refresh.
  Widget _buildSecondaryFilters(BookingQueueController controller) {
    final rooms = controller.roomOptions;
    final selectedRoom = controller.selectedRoom;
    final selectedInspection = controller.inspectionFilter;
    final dateFilter = controller.dateFilter;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String?>(
            key: const ValueKey('room-filter'),
            value: selectedRoom,
            hint: const Text('All rooms'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('All rooms'),
              ),
              for (final room in rooms)
                DropdownMenuItem<String?>(
                  value: room.id,
                  child: Text(room.name),
                ),
            ],
            onChanged: controller.setRoomFilter,
          ),
          DropdownButton<String?>(
            key: const ValueKey('inspection-filter'),
            value: selectedInspection,
            hint: const Text('All inspections'),
            items: [
              for (final option in BookingQueueController.inspectionFilters)
                DropdownMenuItem<String?>(
                  value: option == BookingQueueController.allFilter
                      ? null
                      : option,
                  child: Text(
                    option == BookingQueueController.allFilter
                        ? 'All inspections'
                        : option,
                  ),
                ),
            ],
            onChanged: controller.setInspectionFilter,
          ),
          ActionChip(
            label: Text(dateFilter ?? 'All days'),
            onPressed: _pickDay,
          ),
          if (dateFilter != null)
            IconButton(
              onPressed: () => controller.setDateFilter(null),
              icon: const Icon(Icons.close, size: 18),
              tooltip: 'Clear day filter',
            ),
        ],
      ),
    );
  }

  /// Membuat satu filter chip.
  Widget _buildFilterChip(
    BookingQueueController controller, {
    required String label,
    required BookingStatus? status,
  }) {
    final isSelected = controller.statusFilter == status;

    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => controller.setStatusFilter(status),
      showCheckmark: false,
      selectedColor: AppColors.lavender,
      backgroundColor: AppColors.surface,
      side: BorderSide(
        color: isSelected ? AppColors.primary : AppColors.border,
      ),
      labelStyle: TextStyle(
        color: isSelected ? AppColors.primary : AppColors.textSecondary,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }

  /// Menampilkan daftar kartu permohonan.
  Widget _buildBookingList(List<Booking> bookings) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      itemCount: bookings.length,
      itemBuilder: (context, index) {
        final booking = bookings[index];

        return BookingRequestCard(
          booking: booking,
          onTap: () => _openBookingDetail(booking),
        );
      },
    );
  }

  /// Menampilkan tampilan ketika hasil filter kosong.
  Widget _buildEmptyState(BookingQueueController controller) {
    return _buildMessage(
      icon: Icons.assignment_outlined,
      title: 'No requests yet',
      message: 'New booking requests will appear here.',
      actionLabel: 'Refresh',
      onAction: controller.reload,
    );
  }

  Widget _buildFilteredEmpty(BookingQueueController controller) {
    return _buildMessage(
      icon: Icons.filter_alt_off_outlined,
      title: 'No matching requests',
      message: 'No request matches these filters.',
      actionLabel: 'Clear Filters',
      onAction: controller.clearFilters,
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
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 64,
              color: AppColors.textSecondary.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTextStyles.sectionTitle,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyles.body.copyWith(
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
}
