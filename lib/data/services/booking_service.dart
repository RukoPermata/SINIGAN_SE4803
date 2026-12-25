import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/bookings/data/models/booking.dart';

abstract class BookingApi {
  Future<List<Booking>> getBookings();
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  });
  Future<Booking> approveBooking(String id);
  Future<Booking> rejectBooking(String id, String reason);
  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  });
  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  });
}

/// Endpoint service for booking requests and inspections over the shared
/// transport.
class BookingService implements BookingApi {
  BookingService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<List<Booking>> getBookings() {
    return withRefresh(
      () => transport.request<List<Booking>>(
        'get',
        '/bookings',
        parse: (b) => (b as List<dynamic>)
            .map((e) => Booking.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  @override
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) {
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return withRefresh(
      () => transport.request<Booking>(
        'post',
        '/bookings',
        body: {
          'roomId': roomId,
          'date': dateStr,
          'startTime': startTime,
          'endTime': endTime,
          'purpose': purpose,
        },
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<Booking> approveBooking(String id) {
    return withRefresh(
      () => transport.request<Booking>(
        'patch',
        '/bookings/$id/approve',
        body: {},
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<Booking> rejectBooking(String id, String reason) {
    return withRefresh(
      () => transport.request<Booking>(
        'patch',
        '/bookings/$id/reject',
        body: {'rejectionReason': reason},
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  }) {
    return withRefresh(
      () => transport.request<Booking>(
        'patch',
        '/bookings/$id/photos',
        body: {
          'beforePhotoUrl': ?beforePhotoUrl,
          'afterPhotoUrl': ?afterPhotoUrl,
        },
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  }) {
    return withRefresh(
      () => transport.request<Booking>(
        'patch',
        '/bookings/$id/inspection',
        body: {
          'inspectionStatus': inspectionStatus,
          'inspectionNotes': ?inspectionNotes,
        },
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }
}

class ApiClientBookingApi implements BookingApi, RemoteApi {
  const ApiClientBookingApi();

  BookingService get _service => BookingService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<List<Booking>> getBookings() => _service.getBookings();
  @override
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) => _service.createBooking(
    roomId: roomId,
    date: date,
    startTime: startTime,
    endTime: endTime,
    purpose: purpose,
  );
  @override
  Future<Booking> approveBooking(String id) => _service.approveBooking(id);
  @override
  Future<Booking> rejectBooking(String id, String reason) =>
      _service.rejectBooking(id, reason);
  @override
  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  }) => _service.updateBookingPhotos(
    id,
    beforePhotoUrl: beforePhotoUrl,
    afterPhotoUrl: afterPhotoUrl,
  );
  @override
  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  }) => _service.inspectBooking(
    id,
    inspectionStatus: inspectionStatus,
    inspectionNotes: inspectionNotes,
  );
}
