import 'package:get/get.dart';

import '../../../data/mock_data_store.dart';
import '../../auth/controllers/auth_store.dart';
import '../data/models/booking.dart';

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
