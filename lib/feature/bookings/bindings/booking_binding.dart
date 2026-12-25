import 'package:flutter/foundation.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/room_repository.dart';
import '../../dashboard/controllers/admin_dashboard_controller.dart';
import '../../rooms/data/models/availability.dart';
import '../controllers/booking_form_view_model.dart';
import '../controllers/booking_history_controller.dart';
import '../controllers/booking_queue_controller.dart';
import '../controllers/booking_review_controller.dart';

/// Wires booking route ViewModels to the shared repositories.
class BookingBinding {
  const BookingBinding._();

  static RoomRepository register() => RoomRepository.instance;

  /// Registers the single booking repository in the GetX container.
  static BookingRepository registerBookings() => BookingRepository.instance;

  /// Route-local student history model reading only the signed-in account.
  static BookingHistoryController historyController() =>
      BookingHistoryController(
        repository: registerBookings(),
        recovery: registerBookings(),
      );

  /// Route-local admin queue model reading the confirmed booking rows.
  static BookingQueueController queueController() =>
      BookingQueueController(repository: registerBookings());

  /// Route-local admin dashboard model deriving counts from the same owner.
  static AdminDashboardController dashboardController() =>
      AdminDashboardController(repository: registerBookings());

  /// Route-local review model resolving one booking by ID from the owner.
  static BookingReviewController reviewController(String bookingId) =>
      BookingReviewController(
        bookingId: bookingId,
        repository: registerBookings(),
      );

  /// Route-local form model that validates the edited slot against the same
  /// authenticated occupancy projection the calendar uses and submits through
  /// the durable attempt owner.
  static BookingFormViewModel formViewModel({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
  }) => BookingFormViewModel(
    roomId: roomId,
    repository: _OccupancyAdapter(),
    submissions: registerBookings(),
    date: date,
    startTime: startTime,
    endTime: endTime,
  );
}

/// Relays occupancy reads to [RoomRepository], which owns the cache.
class _OccupancyAdapter implements BookingOccupancyRepository {
  final RoomRepository _rooms = BookingBinding.register();

  @override
  RoomAvailability? occupancyFor(String roomId, String date) =>
      _rooms.occupancyFor(roomId, date);

  @override
  bool occupancyFailedFor(String roomId, String date) =>
      _rooms.occupancyFailedFor(roomId, date);

  @override
  bool occupancyLoading(String roomId, String date) =>
      _rooms.occupancyLoading(roomId, date);

  @override
  Future<RoomAvailability?> refreshOccupancy(String roomId, String date) =>
      _rooms.refreshOccupancy(roomId, date);

  @override
  VoidCallback listen(VoidCallback listener) {
    _rooms.addListener(listener);
    return () => _rooms.removeListener(listener);
  }
}
