import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../core/helper/date_time_utils.dart';
import '../../feature/rooms/data/models/availability.dart';

/// Read-only occupancy endpoint for one room and civil date.
abstract class AvailabilityApi {
  /// Authenticated `GET /rooms/:id/availability?date=YYYY-MM-DD`.
  Future<RoomAvailability> getAvailability({
    required String roomId,
    required String date,
  });
}

/// Endpoint service for room occupancy over the shared [ApiTransport].
///
/// The client always sends an explicit room and civil date. Responses are
/// validated before use: the echoed room and date must match the request,
/// approved bookings carry only their two time keys, and every interval must
/// be a complete `HH:mm` pair with start before end. Nothing here ever creates
/// a history entry or a booking.
class AvailabilityService implements AvailabilityApi {
  AvailabilityService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<RoomAvailability> getAvailability({
    required String roomId,
    required String date,
  }) {
    if (!CampusTime.isValidCivilDate(date)) {
      throw ApiException(
        'date must be a real YYYY-MM-DD civil date',
        kind: ApiErrorKind.validation,
      );
    }
    return withRefresh(
      () => transport.request<RoomAvailability>(
        'get',
        '/rooms/$roomId/availability',
        query: {'date': date},
        parse: (body) => parseAvailability(body, roomId: roomId, date: date),
      ),
    );
  }

  /// Validates and maps one availability payload.
  ///
  /// Mismatched room or date keys, an inactive room, incomplete or reversed
  /// intervals, extra booking fields and malformed lists are all rejected, so
  /// the calendar only ever receives a projection it can trust.
  static RoomAvailability parseAvailability(
    dynamic body, {
    required String roomId,
    required String date,
  }) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('Expected availability object');
    }

    final room = body['room'];
    if (room is! Map<String, dynamic> || room['id'] is! String) {
      throw const FormatException('Availability room is invalid');
    }
    if (room['id'] != roomId) {
      throw const FormatException('Availability room does not match request');
    }
    final isActive = room['isActive'];
    if (isActive is! bool) {
      throw const FormatException('Availability room status is invalid');
    }

    final echoedDate = body['date'];
    if (echoedDate is! String || !CampusTime.isValidCivilDate(echoedDate)) {
      throw const FormatException('Availability date is invalid');
    }
    if (echoedDate != date) {
      throw const FormatException('Availability date does not match request');
    }

    final dayOfWeek = body['dayOfWeek'];
    if (dayOfWeek is! int || dayOfWeek < 1 || dayOfWeek > 7) {
      throw const FormatException('Availability dayOfWeek is invalid');
    }

    final blocked = body['isBlockedByBlackout'];
    if (blocked is! bool) {
      throw const FormatException('Availability blackout flag is invalid');
    }

    final blackouts = body['blackouts'];
    if (blackouts is! List) {
      throw const FormatException('Availability blackouts list is invalid');
    }
    if (blocked && blackouts.isEmpty) {
      throw const FormatException(
        'Blocked availability must name the covering closure',
      );
    }

    final regular = _parseIntervals(
      body['regularSchedules'],
      'regularSchedules',
    );
    final approved = _parseApproved(body['approvedBookings']);

    return RoomAvailability(
      roomId: roomId,
      roomActive: isActive,
      date: echoedDate,
      dayOfWeek: dayOfWeek,
      isBlockedByBlackout: blocked,
      regularIntervals: regular,
      approvedIntervals: approved,
    );
  }

  static List<({String startTime, String endTime})> _parseIntervals(
    dynamic value,
    String field,
  ) {
    if (value is! List) {
      throw FormatException('Availability $field list is invalid');
    }
    return value.map((entry) {
      if (entry is! Map<String, dynamic>) {
        throw FormatException('Availability $field entry is invalid');
      }
      return _interval(entry, field);
    }).toList();
  }

  /// Approved bookings must carry only their two time keys; any extra field
  /// (ID, requester, purpose, notes, evidence) is a contract failure.
  static List<({String startTime, String endTime})> _parseApproved(
    dynamic value,
  ) {
    if (value is! List) {
      throw const FormatException(
        'Availability approvedBookings list is invalid',
      );
    }
    return value.map((entry) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException(
          'Availability approvedBookings entry is invalid',
        );
      }
      final keys = entry.keys.toSet();
      if (keys.length != 2 ||
          !keys.contains('startTime') ||
          !keys.contains('endTime')) {
        throw const FormatException(
          'Approved booking projection must contain only startTime and endTime',
        );
      }
      return _interval(entry, 'approvedBookings');
    }).toList();
  }

  static ({String startTime, String endTime}) _interval(
    Map<String, dynamic> entry,
    String field,
  ) {
    final start = entry['startTime'];
    final end = entry['endTime'];
    if (start is! String || end is! String) {
      throw FormatException('Availability $field interval is incomplete');
    }
    if (!CampusTime.isValidInterval(start, end)) {
      throw FormatException('Availability $field interval is invalid');
    }
    return (startTime: start, endTime: end);
  }
}

/// Production adapter bound to the shared client.
class ApiClientAvailabilityApi implements AvailabilityApi, RemoteApi {
  const ApiClientAvailabilityApi();

  AvailabilityService get _service => AvailabilityService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<RoomAvailability> getAvailability({
    required String roomId,
    required String date,
  }) => _service.getAvailability(roomId: roomId, date: date);
}
