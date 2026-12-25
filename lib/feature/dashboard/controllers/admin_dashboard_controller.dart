import 'package:get/get.dart';

import '../../../data/mock_data_store.dart';
import '../../bookings/data/models/booking.dart';

/// ViewModel for the admin Dashboard tab (FR-09).
///
/// Owns booking metrics and the recent pending list; the widget only renders
/// what these getters say.
class AdminDashboardController extends GetxController {
  AdminDashboardController({MockDataStore? store})
    : _store = store ?? MockDataStore.instance;

  final MockDataStore _store;

  List<Booking> get bookings => _store.bookings;

  int get totalBookings => bookings.length;

  List<Booking> get pendingBookings => bookings
      .where((booking) => booking.status == BookingStatus.pending)
      .toList();

  int get approvedCount => bookings
      .where((booking) => booking.status == BookingStatus.approved)
      .length;

  int get rejectedCount => bookings
      .where((booking) => booking.status == BookingStatus.rejected)
      .length;

  /// First three pending requests, newest first.
  List<Booking> get recentPendingBookings {
    final pending = pendingBookings;
    pending.sort((a, b) {
      final ad = a.createdAt ?? a.date;
      final bd = b.createdAt ?? b.date;
      return bd.compareTo(ad);
    });
    return pending.take(3).toList();
  }
}
