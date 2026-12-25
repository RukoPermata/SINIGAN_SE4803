import 'package:flutter/foundation.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/room_repository.dart';
import '../../bookings/data/models/booking.dart';
import '../../rooms/data/models/room.dart';
import '../controllers/inspection_queue_controller.dart';

/// Wires the inspection route ViewModels to the shared repositories.
class InspectionBinding {
  const InspectionBinding._();

  /// Route-local admin inspection queue reading the confirmed booking owner
  /// and the room owner for the real target layout.
  static InspectionQueueController queueController() =>
      InspectionQueueController(repository: _InspectionRepositoryAdapter());
}

/// Adapts the booking and room owners to the narrow queue contract.
///
/// The adapter holds no state of its own: every read resolves the current
/// confirmed records, so a decision made in the detail screen is reflected by
/// the queue without any local completion set.
class _InspectionRepositoryAdapter implements InspectionQueueRepository {
  final BookingRepository _bookings = BookingRepository.instance;
  final RoomRepository _rooms = RoomRepository.instance;

  @override
  List<Booking> get bookings => _bookings.bookings;

  @override
  bool get bookingsConfirmed => _bookings.bookingsConfirmed;

  @override
  bool get bookingsFailed => _bookings.bookingsFailed;

  @override
  Room? roomFor(String roomId) => _rooms.getRoomById(roomId);

  @override
  VoidCallback listen(VoidCallback listener) {
    // Both owners publish; a changed room target must rebuild the queue too.
    _bookings.addListener(listener);
    _rooms.addListener(listener);
    return () {
      _bookings.removeListener(listener);
      _rooms.removeListener(listener);
    };
  }

  @override
  Future<bool> refreshBookings() => _bookings.refreshBookings();
}
