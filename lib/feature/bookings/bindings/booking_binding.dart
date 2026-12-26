import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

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

  /// Registers the student history controller for the shell's lifetime.
  static BookingHistoryController registerHistory() {
    if (Get.isRegistered<BookingHistoryController>()) {
      return Get.find<BookingHistoryController>();
    }
    final controller = BookingHistoryController(
      repository: registerBookings(),
      recovery: registerBookings(),
    );
    Get.put<BookingHistoryController>(controller, permanent: true);
    return controller;
  }

  /// Registers the admin queue controller for the shell's lifetime.
  static BookingQueueController registerQueue() {
    if (Get.isRegistered<BookingQueueController>()) {
      return Get.find<BookingQueueController>();
    }
    final controller = BookingQueueController(repository: registerBookings());
    Get.put<BookingQueueController>(controller, permanent: true);
    return controller;
  }

  /// Registers the admin dashboard controller for the shell's lifetime.
  static AdminDashboardController registerDashboard() {
    if (Get.isRegistered<AdminDashboardController>()) {
      return Get.find<AdminDashboardController>();
    }
    final controller = AdminDashboardController(
      repository: registerBookings(),
    );
    Get.put<AdminDashboardController>(controller, permanent: true);
    return controller;
  }

  /// Route-local review model resolving one booking by ID from the owner.
  static BookingReviewController registerReview(String bookingId) {
    final controller = BookingReviewController(
      bookingId: bookingId,
      repository: registerBookings(),
    );
    Get.put<BookingReviewController>(controller);
    return controller;
  }

  /// Route-local form model that validates the edited slot against the same
  /// authenticated occupancy projection the calendar uses and submits through
  /// the durable attempt owner.
  static BookingFormViewModel registerForm({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
  }) {
    final controller = BookingFormViewModel(
      roomId: roomId,
      repository: _OccupancyAdapter(),
      submissions: registerBookings(),
      date: date,
      startTime: startTime,
      endTime: endTime,
    );
    Get.put<BookingFormViewModel>(controller);
    return controller;
  }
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
