import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/room_repository.dart';
import '../../bookings/data/models/booking.dart';
import '../../rooms/data/models/room.dart';
import '../controllers/inspection_detail_controller.dart';
import '../controllers/inspection_queue_controller.dart';

/// Wires the inspection route ViewModels to the shared repositories.
class InspectionBinding {
  const InspectionBinding._();

  /// Registers the admin inspection queue for the shell's lifetime.
  static InspectionQueueController registerQueue() {
    if (Get.isRegistered<InspectionQueueController>()) {
      return Get.find<InspectionQueueController>();
    }
    final controller = InspectionQueueController(
      repository: _InspectionRepositoryAdapter(),
    );
    Get.put<InspectionQueueController>(controller, permanent: true);
    return controller;
  }

  /// Route-local inspection detail resolving one booking by ID and sending
  /// the decision with the evidence revision that was displayed.
  static InspectionDetailController registerDetail(String bookingId) {
    final controller = InspectionDetailController(
      bookingId: bookingId,
      repository: _InspectionRepositoryAdapter(),
    );
    Get.put<InspectionDetailController>(controller);
    return controller;
  }
}

/// Adapts the booking and room owners to the narrow inspection contracts.
///
/// The adapter holds no state of its own: every read resolves the current
/// confirmed records, so a decision made in the detail screen is reflected by
/// the queue without any local completion set.
class _InspectionRepositoryAdapter
    implements InspectionQueueRepository, InspectionDetailRepository {
  final BookingRepository _bookings = BookingRepository.instance;
  final RoomRepository _rooms = RoomRepository.instance;

  @override
  List<Booking> get bookings => _bookings.bookings;

  @override
  bool get bookingsConfirmed => _bookings.bookingsConfirmed;

  @override
  bool get bookingsFailed => _bookings.bookingsFailed;

  @override
  Booking? byId(String id) => _bookings.byId(id);

  @override
  Room? roomFor(String roomId) => _rooms.getRoomById(roomId);

  @override
  VoidCallback listen(VoidCallback listener) {
    // Both owners publish; a changed room target must rebuild the views too.
    _bookings.addListener(listener);
    _rooms.addListener(listener);
    return () {
      _bookings.removeListener(listener);
      _rooms.removeListener(listener);
    };
  }

  @override
  Future<bool> refreshBookings() => _bookings.refreshBookings();

  @override
  Future<Booking?> rereadBooking(String bookingId) =>
      _bookings.rereadBooking(bookingId);

  @override
  Future<Booking> inspectWithEvidence(
    String bookingId,
    String inspectionStatus, {
    required String evidenceRevision,
    String? notes,
  }) => _bookings.inspectBooking(
    bookingId,
    inspectionStatus,
    evidenceRevision: evidenceRevision,
    notes: notes,
  );
}
