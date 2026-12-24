// PIC: Rayazka - Booking Requests Screen - FR-13
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../config/theme/app_text_styles.dart';
import '../../shared/data/mock_data_store.dart';
import '../../shared/data/models/booking.dart';
import 'widgets/booking_request_card.dart';
import 'booking_review_screen.dart';

/// Halaman daftar permohonan peminjaman untuk admin.
/// - Mengambil data booking dari MockDataStore.
/// - Menampilkan daftar BookingRequestCard.
/// - Memfilter booking berdasarkan status.
/// - Menangani interaksi ketika kartu ditekan.

/// Halaman review detail akan disambungkan pada tahap berikutnya.

/// ViewModel for [BookingRequestsScreen] (FR-13).
///
/// Owns the status filter and the ordering rule: pending requests first, then
/// newest first.
class BookingRequestsController extends GetxController {
  BookingRequestsController({MockDataStore? store})
    : _store = store ?? MockDataStore.instance;

  final MockDataStore _store;

  BookingStatus? _selectedStatus;
  BookingStatus? get selectedStatus => _selectedStatus;

  /// Bookings matching the selected status, pending first then newest.
  List<Booking> get filteredBookings {
    final bookings = _selectedStatus == null
        ? List<Booking>.from(_store.bookings)
        : _store.bookings
              .where((booking) => booking.status == _selectedStatus)
              .toList();
    bookings.sort((first, second) {
      final firstIsPending = first.status == BookingStatus.pending;
      final secondIsPending = second.status == BookingStatus.pending;
      if (firstIsPending && !secondIsPending) return -1;
      if (!firstIsPending && secondIsPending) return 1;
      final firstDate =
          first.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final secondDate =
          second.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return secondDate.compareTo(firstDate);
    });
    return bookings;
  }

  bool get isEmpty => filteredBookings.isEmpty;

  void selectStatus(BookingStatus? status) {
    if (_selectedStatus == status) return;
    _selectedStatus = status;
    update();
  }
}

class BookingRequestsScreen extends StatefulWidget {
  const BookingRequestsScreen({super.key});

  @override
  State<BookingRequestsScreen> createState() => _BookingRequestsScreenState();
}

class _BookingRequestsScreenState extends State<BookingRequestsScreen> {
  late final BookingRequestsController _controller;

  @override
  void initState() {
    super.initState();
    _controller = BookingRequestsController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// BookingReviewScreen dibuka kalau kartu ditekan
  Future<void> _openBookingDetail(Booking booking) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BookingReviewScreen(booking: booking)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Booking Requests'),
        automaticallyImplyLeading: false,
      ),
      body: GetBuilder<MockDataStore>(
        init: MockDataStore.instance,
        builder: (_) => GetBuilder<BookingRequestsController>(
          init: _controller,
          builder: (controller) {
            final bookings = controller.filteredBookings;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPageHeader(),
                _buildStatusFilters(controller),
                const SizedBox(height: 8),
                Expanded(
                  child: bookings.isEmpty
                      ? _buildEmptyState(controller)
                      : _buildBookingList(bookings),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Header singkat halaman.
  Widget _buildPageHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Text(
        'Review and manage room booking requests.',
        style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
      ),
    );
  }

  /// Membuat filter status dalam bentuk chip horizontal.
  Widget _buildStatusFilters(BookingRequestsController controller) {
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

  /// Membuat satu filter chip.
  Widget _buildFilterChip(
    BookingRequestsController controller, {
    required String label,
    required BookingStatus? status,
  }) {
    final isSelected = controller.selectedStatus == status;

    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => controller.selectStatus(status),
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
  Widget _buildEmptyState(BookingRequestsController controller) {
    final selectedStatus = controller.selectedStatus;
    final filterLabel = selectedStatus == null
        ? 'requests'
        : '${selectedStatus.label.toLowerCase()} requests';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.assignment_outlined,
              size: 64,
              color: AppColors.textSecondary.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              'No $filterLabel',
              textAlign: TextAlign.center,
              style: AppTextStyles.sectionTitle,
            ),
            const SizedBox(height: 8),
            Text(
              'No requests match this filter.',
              textAlign: TextAlign.center,
              style: AppTextStyles.body.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
