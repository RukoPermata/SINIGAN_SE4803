import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../core/helper/date_time_utils.dart';
import '../../../data/repositories/session_repository.dart';
import '../data/models/booking.dart';

/// The confirmed booking cache the admin queue reads.
///
/// The queue is a projection over the single booking owner: it never holds its
/// own copy of a row, so a confirmed decision is visible immediately and a
/// stale snapshot can never survive a refresh.
abstract interface class BookingQueueRepository {
  List<Booking> get bookings;
  bool get bookingsConfirmed;
  bool get bookingsFailed;
  VoidCallback listen(VoidCallback listener);
  Future<bool> refreshBookings();
}

/// What the admin queue should show right now.
enum BookingQueueState {
  /// Confirmed rows (possibly none after filtering).
  ready,

  /// Confirmed and genuinely empty: no request exists yet.
  empty,

  /// Unconfirmed cache: rows may be old until a read succeeds.
  stale,

  /// The read failed and nothing is confirmed.
  failed,
}

/// ViewModel for the admin booking queue (FR-13).
///
/// Reads only the confirmed rows of the single booking owner, keeps the
/// status, room, day and inspection filters across a refresh, distinguishes an
/// empty queue from a failed read, and offers a retry for both. The role guard
/// keeps the queue admin-only: a student session sees no rows and cannot
/// trigger a queue read.
class BookingQueueController extends GetxController with ReactiveRevision {
  BookingQueueController({
    required this.repository,
    bool Function()? readIsAdmin,
  }) : _readIsAdmin = readIsAdmin ?? _sessionIsAdmin;

  /// The confirmed booking cache this queue projects.
  final BookingQueueRepository repository;
  final bool Function() _readIsAdmin;

  static const String allFilter = 'All';
  static const List<String> inspectionFilters = [
    allFilter,
    'pending',
    'verified',
    'flagged',
  ];

  /// True when the signed-in account may see the queue.
  bool get canView => _readIsAdmin();

  final Rx<BookingStatus?> _statusFilter = Rx<BookingStatus?>(null);
  final RxnString _roomFilter = RxnString();
  final RxnString _dateFilter = RxnString();
  final RxnString _inspectionFilter = RxnString();

  BookingStatus? get statusFilter => _statusFilter.value;

  /// Selected room ID, or null for every room.
  String? get roomFilter => _roomFilter.value;

  /// Selected civil day `YYYY-MM-DD`, or null for every day.
  String? get dateFilter => _dateFilter.value;

  /// Selected inspection status, or null for every inspection state.
  String? get inspectionFilter => _inspectionFilter.value;

  bool get hasFilters =>
      _statusFilter.value != null ||
      _roomFilter.value != null ||
      _dateFilter.value != null ||
      _inspectionFilter.value != null;

  /// The confirmed rows of the owner, pending first then newest first.
  ///
  /// Re-derived on every read from the repository, so a row replaced by a
  /// decision is never shown from an older snapshot.
  List<Booking> get allBookings {
    if (!canView) return const [];
    final rows = List<Booking>.of(repository.bookings);
    rows.sort((first, second) {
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
    return rows;
  }

  /// Rows matching every active filter.
  List<Booking> get bookings {
    final status = _statusFilter.value;
    final room = _roomFilter.value;
    final date = _dateFilter.value;
    final inspection = _inspectionFilter.value;
    return allBookings.where((booking) {
      if (status != null && booking.status != status) return false;
      if (room != null && booking.roomId != room) return false;
      if (date != null && CampusTime.formatCivil(booking.date) != date) {
        return false;
      }
      if (inspection != null && booking.inspectionStatus != inspection) {
        return false;
      }
      return true;
    }).toList();
  }

  bool get isEmpty => bookings.isEmpty;

  /// Distinct rooms present in the confirmed rows, for the room filter.
  List<({String id, String name})> get roomOptions {
    final seen = <String, String>{};
    for (final booking in allBookings) {
      seen.putIfAbsent(booking.roomId, () => booking.roomName);
    }
    return [
      for (final entry in seen.entries) (id: entry.key, name: entry.value),
    ];
  }

  /// The room filter cleared once the room is absent from the confirmed rows,
  /// so a dropdown never binds a value missing from its items.
  String? get selectedRoom {
    final room = _roomFilter.value;
    if (room == null) return null;
    return roomOptions.any((option) => option.id == room) ? room : null;
  }

  /// True when the last read failed while confirmed rows are shown.
  bool get refreshFailed =>
      repository.bookingsFailed && repository.bookingsConfirmed;

  BookingQueueState get state {
    if (!canView) return BookingQueueState.empty;
    if (allBookings.isNotEmpty) {
      return repository.bookingsConfirmed
          ? BookingQueueState.ready
          : BookingQueueState.stale;
    }
    if (repository.bookingsFailed) return BookingQueueState.failed;
    if (!repository.bookingsConfirmed) return BookingQueueState.stale;
    return BookingQueueState.empty;
  }

  /// Re-reads the queue; keeps the confirmed rows and every filter on failure.
  ///
  /// Named [reload] (not `refresh`) so it never shadows the GetX notifier's
  /// internal `refresh()`, which `update()` depends on.
  Future<void> reload() async {
    if (!canView) return;
    await repository.refreshBookings();
  }

  void setStatusFilter(BookingStatus? status) {
    if (_statusFilter.value == status) return;
    _statusFilter.value = status;
  }

  void setRoomFilter(String? roomId) {
    if (_roomFilter.value == roomId) return;
    _roomFilter.value = roomId;
  }

  void setDateFilter(DateTime? day) {
    final next = day == null ? null : CampusTime.formatCivil(day);
    if (_dateFilter.value == next) return;
    _dateFilter.value = next;
  }

  void setInspectionFilter(String? status) {
    if (_inspectionFilter.value == status) return;
    _inspectionFilter.value = status;
  }

  /// Drops every filter; the underlying collection is never touched.
  void clearFilters() {
    if (!hasFilters) return;
    _statusFilter.value = null;
    _roomFilter.value = null;
    _dateFilter.value = null;
    _inspectionFilter.value = null;
  }

  static bool _sessionIsAdmin() => SessionRepository.instance.isAdmin;

  VoidCallback? _unsubscribe;
  VoidCallback? _unsubscribeAuth;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = repository.listen(update);
    _unsubscribeAuth = SessionRepository.instance.addListener(update);
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    _unsubscribeAuth?.call();
    super.onClose();
  }
}
