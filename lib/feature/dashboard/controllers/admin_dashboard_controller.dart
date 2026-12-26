import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../core/helper/date_time_utils.dart';
import '../../bookings/data/models/booking.dart';

/// The confirmed booking cache the dashboard counts are derived from.
///
/// The dashboard never keeps a second counter: every number is a projection
/// over the single booking owner, so a confirmed decision is reflected on the
/// next build and a refused decision changes nothing.
abstract interface class AdminDashboardRepository {
  List<Booking> get bookings;
  bool get bookingsConfirmed;
  bool get bookingsFailed;
  VoidCallback listen(VoidCallback listener);
  Future<bool> refreshBookings();
}

/// ViewModel for the admin Dashboard tab (FR-09).
///
/// Owns booking metrics and the recent pending list; the widget only renders
/// what these getters say. Counts are derived from the confirmed records —
/// never from a filtered subset and never from a second fetch — and the
/// "today" bucket uses the campus (WIB) day.
class AdminDashboardController extends GetxController with ReactiveRevision {
  AdminDashboardController({required this.repository});

  /// The confirmed booking owner every count is derived from.
  final AdminDashboardRepository repository;

  /// All confirmed booking records, newest first.
  List<Booking> get bookings {
    final rows = List<Booking>.of(repository.bookings);
    rows.sort((a, b) {
      final ad = a.createdAt ?? a.date;
      final bd = b.createdAt ?? b.date;
      return bd.compareTo(ad);
    });
    return rows;
  }

  int get totalBookings => bookings.length;

  List<Booking> get pendingBookings => bookings
      .where((booking) => booking.status == BookingStatus.pending)
      .toList();

  int get pendingCount => pendingBookings.length;

  int get approvedCount => bookings
      .where((booking) => booking.status == BookingStatus.approved)
      .length;

  int get rejectedCount => bookings
      .where((booking) => booking.status == BookingStatus.rejected)
      .length;

  /// Approved bookings whose activity day is today in Asia/Jakarta.
  int get approvedTodayCount {
    final today = CampusTime.today();
    return bookings
        .where(
          (booking) =>
              booking.status == BookingStatus.approved &&
              CampusTime.formatCivil(booking.date) == today,
        )
        .length;
  }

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

  /// True when the last read failed while confirmed rows are shown.
  bool get refreshFailed =>
      repository.bookingsFailed && repository.bookingsConfirmed;

  /// True when the last read failed and nothing is confirmed yet.
  bool get failed => repository.bookingsFailed && !repository.bookingsConfirmed;

  /// Re-reads the confirmed records; the counts are re-derived from them.
  ///
  /// Named [reload] (not `refresh`) so it never shadows the GetX notifier's
  /// internal `refresh()`, which `update()` depends on.
  Future<void> reload() async {
    await repository.refreshBookings();
  }

  VoidCallback? _unsubscribe;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = repository.listen(update);
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    super.onClose();
  }
}
