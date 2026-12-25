import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../auth/controllers/auth_store.dart';
import '../data/models/booking.dart';

/// The confirmed booking cache and reads the student history needs.
abstract interface class BookingHistoryRepository {
  List<Booking> get bookings;
  bool get bookingsConfirmed;
  bool get bookingsFailed;
  VoidCallback listen(VoidCallback listener);
  Future<bool> refreshBookings();
}

/// What the student history should show right now.
enum BookingHistoryState {
  /// Confirmed entries (possibly empty after filtering).
  ready,

  /// Confirmed empty history: the student has no bookings.
  empty,

  /// Unconfirmed cache: entries may be old until a read succeeds.
  stale,

  /// Read failed with no confirmed entries.
  failed,
}

/// ViewModel for the student booking history (FR-08, FR-15).
///
/// Observes only the signed-in account: the visible rows are the confirmed
/// bookings whose NIM matches the session identity. The status filter is
/// preserved across refresh, and a failed or empty read still allows refresh
/// without losing confirmed entries.
class BookingHistoryController extends GetxController {
  BookingHistoryController({
    BookingHistoryRepository? repository,
    String Function()? readIdentity,
  }) : _repository = repository ?? BookingRepository.instance,
       _readIdentity = readIdentity ?? _sessionIdentity;

  final BookingHistoryRepository _repository;
  final String Function() _readIdentity;

  static const String allFilter = 'All';
  static const List<String> filters = [
    allFilter,
    'Pending',
    'Approved',
    'Rejected',
  ];

  String _filter = allFilter;
  String get filter => _filter;

  static String _sessionIdentity() =>
      AuthStore.instance.currentUser?.identityNumber ?? '';

  /// The signed-in identity (NIM) whose history is shown.
  String get identity => _readIdentity();

  /// The signed-in user's confirmed bookings, newest first.
  List<Booking> get allBookings {
    final nim = identity;
    if (nim.isEmpty) return const [];
    final rows = _repository.bookings.where((b) => b.userNim == nim).toList()
      ..sort((a, b) {
        final ad = a.createdAt ?? a.date;
        final bd = b.createdAt ?? b.date;
        return bd.compareTo(ad);
      });
    return rows;
  }

  /// Bookings matching the selected status label.
  List<Booking> get bookings {
    final all = allBookings;
    if (_filter == allFilter) return all;
    return all.where((booking) => booking.status.label == _filter).toList();
  }

  bool get isEmpty => bookings.isEmpty;

  /// True when the last read failed while confirmed entries are shown.
  bool get refreshFailed =>
      _repository.bookingsFailed && _repository.bookingsConfirmed;

  BookingHistoryState get state {
    final hasRows = allBookings.isNotEmpty;
    if (hasRows) {
      return _repository.bookingsConfirmed
          ? BookingHistoryState.ready
          : BookingHistoryState.stale;
    }
    if (_repository.bookingsFailed) return BookingHistoryState.failed;
    if (!_repository.bookingsConfirmed) return BookingHistoryState.stale;
    return BookingHistoryState.empty;
  }

  /// Re-reads the history; keeps confirmed entries and the filter on failure.
  ///
  /// Named [reload] (not `refresh`) so it never shadows the GetX notifier's
  /// internal `refresh()`, which `update()` depends on.
  Future<void> reload() async {
    await _repository.refreshBookings();
  }

  void setFilter(String value) {
    if (_filter == value) return;
    _filter = value;
    update();
  }

  VoidCallback? _unsubscribe;
  VoidCallback? _unsubscribeAuth;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = _repository.listen(update);
    if (_readIdentity == _sessionIdentity) {
      _unsubscribeAuth = AuthStore.instance.addListener(update);
    }
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    _unsubscribeAuth?.call();
    super.onClose();
  }
}
