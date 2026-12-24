import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../core/helpers/date_time_utils.dart';
import '../../../core/resource/widgets/status_badge.dart';
import '../../../feature/auth/controllers/auth_store.dart';
import '../../shared/data/mock_data_store.dart';
import '../../shared/data/models/booking.dart';

/// Riwayat peminjaman mahasiswa beserta alasan penolakan (FR-08, FR-15).

/// ViewModel for [BookingHistoryScreen].
///
/// Owns the status filter and the "my bookings, newest first" query.
class BookingHistoryController extends GetxController {
  BookingHistoryController({MockDataStore? store})
    : _store = store ?? MockDataStore.instance;

  final MockDataStore _store;

  static const String allFilter = 'All';
  static const List<String> filters = [
    allFilter,
    'Pending',
    'Approved',
    'Rejected',
  ];

  String _filter = allFilter;
  String get filter => _filter;

  /// The signed-in user's bookings, newest first.
  List<Booking> get allBookings {
    final nim = AuthStore.instance.currentUser?.identityNumber;
    final bookings =
        (nim != null && nim.isNotEmpty
              ? _store.bookingsForUser(nim)
              : _store.bookings.toList())
          ..sort((a, b) {
            final ad = a.createdAt ?? a.date;
            final bd = b.createdAt ?? b.date;
            return bd.compareTo(ad);
          });
    return bookings;
  }

  /// Bookings matching the selected status label.
  List<Booking> get bookings {
    final all = allBookings;
    if (_filter == allFilter) return all;
    return all.where((booking) => booking.status.label == _filter).toList();
  }

  bool get isEmpty => bookings.isEmpty;

  void setFilter(String value) {
    if (_filter == value) return;
    _filter = value;
    update();
  }
}

class BookingHistoryScreen extends StatefulWidget {
  const BookingHistoryScreen({super.key});

  @override
  State<BookingHistoryScreen> createState() => _BookingHistoryScreenState();
}

class _BookingHistoryScreenState extends State<BookingHistoryScreen> {
  late final BookingHistoryController _controller;

  @override
  void initState() {
    super.initState();
    _controller = BookingHistoryController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Booking History'),
        automaticallyImplyLeading: false,
      ),
      body: GetBuilder<MockDataStore>(
        init: MockDataStore.instance,
        builder: (_) => GetBuilder<BookingHistoryController>(
          init: _controller,
          builder: (controller) {
            final bookings = controller.bookings;

            return Column(
              children: [
                _buildFilters(controller),
                Expanded(
                  child: bookings.isEmpty
                      ? _buildEmpty()
                      : RefreshIndicator(
                          onRefresh: MockDataStore.instance.syncFromServer,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                            itemCount: bookings.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final booking = bookings[index];
                              return _buildBookingCard(booking);
                            },
                          ),
                        ),
                ),
              ],
            );
          },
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

  Widget _buildEmpty() {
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
          ],
        ),
      ),
    );
  }
}
