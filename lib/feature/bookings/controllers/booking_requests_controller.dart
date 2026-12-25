import 'package:get/get.dart';

import '../../../data/mock_data_store.dart';
import '../data/models/booking.dart';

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
