import 'package:get/get.dart';

import '../../core/helper/date_time_utils.dart';
import '../../feature/bookings/data/models/booking.dart';

import 'booking_repository.dart';
import 'room_repository.dart';
import 'schedule_repository.dart';
import 'session_repository.dart';

/// Relays confirmed room, class and closure changes to the occupancy cache.
///
/// Registered once at startup and independent of any mounted screen, so a
/// change made while the calendar is hidden still invalidates the affected
/// projections before the calendar is reopened. Approvals are never touched:
/// this only drops cached availability reads, never a booking record.
class AvailabilityInvalidation extends GetxController {
  AvailabilityInvalidation({
    RoomRepository? rooms,
    ScheduleRepository? schedules,
    BookingRepository? bookings,
  }) : _rooms = rooms ?? RoomRepository.instance,
       _schedules = schedules ?? ScheduleRepository.instance,
       _bookings = bookings ?? BookingRepository.instance {
    _rooms.watch(_onRoomChange);
    _schedules.watch(_onScheduleChange);
    _bookings.watch(_onBookingChange);
  }

  final RoomRepository _rooms;
  final ScheduleRepository _schedules;
  final BookingRepository _bookings;

  bool _closed = false;

  /// True once [onClose] detached the watchers.
  bool get isDetached => _closed;

  /// Number of times a room change invalidated projections (tests).
  int roomInvalidations = 0;

  /// Number of times a class or closure change invalidated projections (tests).
  int scheduleInvalidations = 0;

  /// Number of times a booking change invalidated projections (tests).
  int bookingInvalidations = 0;

  static AvailabilityInvalidation? _instance;

  /// Registers the single relay in the GetX container.
  static AvailabilityInvalidation register() {
    if (Get.isRegistered<AvailabilityInvalidation>()) {
      final existing = Get.find<AvailabilityInvalidation>();
      if (!existing.isDetached) return existing;
      Get.delete<AvailabilityInvalidation>(force: true);
    }
    if (_instance == null || _instance!.isDetached) {
      _instance = AvailabilityInvalidation();
    }
    Get.put<AvailabilityInvalidation>(_instance!, permanent: true);
    return _instance!;
  }

  /// A renamed room changes its label only, so every cached day for that room
  /// is dropped; an activity change or deletion also affects the calendar.
  void _onRoomChange(RoomChange change) {
    if (_closed) return;
    final roomId = change.deletedId ?? change.changed?.id;
    if (roomId == null) return;
    roomInvalidations++;
    _rooms.invalidateOccupancy(roomId: roomId);
  }

  /// A class affects its weekday; a closure affects every day in its
  /// inclusive range. A global closure (null room scope) covers every room
  /// but still only the days inside its range.
  void _onScheduleChange(ScheduleChange change) {
    if (_closed) return;
    scheduleInvalidations++;
    final hasRange = change.startDate != null || change.endDate != null;
    if (change.affectsAllRooms && !hasRange) {
      _rooms.invalidateOccupancy(allRooms: true);
      return;
    }
    _rooms.invalidateOccupancyRange(
      roomId: change.affectsAllRooms ? null : change.roomId,
      dayOfWeek: change.dayOfWeek,
      startDate: change.startDate,
      endDate: change.endDate,
    );
  }

  /// A confirmed booking create, approval, rejection or inspection changes the
  /// occupancy of its room on its day, and the student's quota; both are
  /// invalidated even when the calendar or profile tab is hidden.
  void _onBookingChange(BookingChange change) {
    if (_closed) return;
    final booking = change.changed;
    if (booking == null) return;
    bookingInvalidations++;
    _rooms.invalidateOccupancy(
      roomId: booking.roomId,
      date: CampusTime.formatCivil(booking.date),
    );
    // A confirmed create/approval/rejection can change the displayed quota.
    if (change.createdId != null || booking.status != BookingStatus.pending) {
      SessionRepository.instance.refreshProfile().catchError((_) {});
    }
  }

  @override
  void onClose() {
    _closed = true;
    _rooms.unwatch(_onRoomChange);
    _schedules.unwatch(_onScheduleChange);
    _bookings.unwatch(_onBookingChange);
    super.onClose();
  }
}
