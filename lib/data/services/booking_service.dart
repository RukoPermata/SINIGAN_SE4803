import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/bookings/data/models/booking.dart';

abstract class BookingApi {
  Future<List<Booking>> getBookings();

  /// Reads one booking by ID, the same mapped snapshot as the list.
  Future<Booking> getBooking(String id);

  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
    String? idempotencyKey,
  });
  Future<Booking> approveBooking(String id);
  Future<Booking> rejectBooking(String id, String reason);
  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  });

  /// Legacy inspection write without an evidence identity.
  ///
  /// Kept only while older callers and tests migrate: a decision sent without
  /// the displayed revision proves nothing about the reviewed pair, so the
  /// supported client path is [inspectBookingWithEvidence] (task 32a retires
  /// this one).
  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  });

  /// Versioned inspection write: sends the evidence revision the admin
  /// actually displayed with the decision.
  ///
  /// A blank revision is refused locally before any request, so a missing
  /// identity can never authorize a decision.
  Future<Booking> inspectBookingWithEvidence(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
    required String evidenceRevision,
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
        parse: (b) {
          if (b is! List) {
            throw const FormatException('Expected booking list');
          }
          return b.map(Booking.parseWire).toList();
        },
      ),
    );
  }

  /// Reads one booking by ID (the detail snapshot).
  ///
  /// The mapped object carries both photo URLs and the evidence revision from
  /// one server snapshot, exactly like the list and the mutation replies.
  @override
  Future<Booking> getBooking(String id) {
    return withRefresh(
      () => transport.request<Booking>(
        'get',
        '/bookings/$id',
        parse: Booking.parseWire,
      ),
    );
  }

  /// Creates a request; [idempotencyKey] makes a retry of the same draft safe.
  ///
  /// The key is an opaque client value scoped by the server to the
  /// authenticated user: a same-key retry returns the original booking, and
  /// different input under that key is refused with 409.
  @override
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
    String? idempotencyKey,
  }) {
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final key = idempotencyKey?.trim();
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
        headers: {if (key != null && key.isNotEmpty) 'Idempotency-Key': key},
        parse: Booking.parseWire,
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
        parse: Booking.parseWire,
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
        parse: Booking.parseWire,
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
        parse: Booking.parseWire,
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
        parse: Booking.parseWire,
      ),
    );
  }

  @override
  Future<Booking> inspectBookingWithEvidence(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
    required String evidenceRevision,
  }) async {
    // A decision must name the exact revision that was displayed. A missing
    // or blank identity is refused before any request, so an older API that
    // ignores the field can never receive an unversioned decision from this
    // path.
    final revision = evidenceRevision.trim();
    if (revision.isEmpty) {
      throw ApiException(
        'An evidence revision is required for inspection decisions',
        kind: ApiErrorKind.validation,
      );
    }
    return withRefresh(
      () => transport.request<Booking>(
        'patch',
        '/bookings/$id/inspection',
        body: {
          'inspectionStatus': inspectionStatus,
          'inspectionNotes': ?inspectionNotes,
          'evidenceRevision': revision,
        },
        parse: Booking.parseWire,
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
  Future<Booking> getBooking(String id) => _service.getBooking(id);
  @override
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
    String? idempotencyKey,
  }) => _service.createBooking(
    roomId: roomId,
    date: date,
    startTime: startTime,
    endTime: endTime,
    purpose: purpose,
    idempotencyKey: idempotencyKey,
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
  @override
  Future<Booking> inspectBookingWithEvidence(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
    required String evidenceRevision,
  }) => _service.inspectBookingWithEvidence(
    id,
    inspectionStatus: inspectionStatus,
    inspectionNotes: inspectionNotes,
    evidenceRevision: evidenceRevision,
  );
}
