import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../core/helper/date_time_utils.dart';
import '../../feature/schedules/data/models/blackout_period.dart';

abstract class BlackoutApi {
  Future<List<BlackoutPeriod>> getBlackouts();

  /// ID-free create with civil `YYYY-MM-DD` dates; null roomId omits scope.
  Future<BlackoutPeriod> createBlackoutInput(ClosureInput input);

  /// Legacy call forward.
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period);

  /// Edit keeping the old scope when [preserveScope] is true (roomId omitted).
  Future<BlackoutPeriod> updateBlackout(
    BlackoutPeriod period, {
    bool preserveScope = false,
  });

  Future<BlackoutPeriod> toggleBlackoutStatus(String id);
  Future<void> deleteBlackout(String id);
}

/// Endpoint service for blackout periods over the shared transport.
///
/// Sends civil dates (never UTC instants), validates the inclusive range and
/// rejects responses without a server ID, valid dates, or a room label for a
/// non-null room scope (a missing label never implies campus-wide).
class BlackoutService implements BlackoutApi {
  BlackoutService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<List<BlackoutPeriod>> getBlackouts() {
    return withRefresh(
      () => transport.request<List<BlackoutPeriod>>(
        'get',
        '/blackouts',
        parse: (b) {
          if (b is! List) {
            throw const FormatException('Expected blackout list');
          }
          return b.map(_parseBlackout).toList();
        },
      ),
    );
  }

  static void _validateRange(String startDate, String endDate) {
    if (!CampusTime.isValidCivilDate(startDate) ||
        !CampusTime.isValidCivilDate(endDate)) {
      throw const FormatException('Closure dates must be YYYY-MM-DD');
    }
    if (endDate.compareTo(startDate) < 0) {
      throw const FormatException('endDate must not be before startDate');
    }
  }

  /// Invalid drafts are refused before any request is sent.
  static void _validateInputRange(String startDate, String endDate) {
    try {
      _validateRange(startDate, endDate);
    } on FormatException catch (error) {
      throw ApiException(error.message, kind: ApiErrorKind.validation);
    }
  }

  static Map<String, dynamic> _payload(
    ClosureInput input, {
    required bool includeRoomId,
  }) {
    _validateInputRange(input.startDate, input.endDate);
    return {
      if (includeRoomId) 'roomId': input.roomId,
      'title': input.title,
      'reason': input.reason,
      'startDate': input.startDate,
      'endDate': input.endDate,
      'isActive': input.isActive,
      'createdBy': input.createdBy,
    };
  }

  @override
  Future<BlackoutPeriod> createBlackoutInput(ClosureInput input) async {
    // Omission on creation means campus-wide (null scope).
    final body = _payload(input, includeRoomId: !input.appliesToAllRooms);
    return withRefresh(
      () => transport.request<BlackoutPeriod>(
        'post',
        '/blackouts',
        body: body,
        parse: _parseBlackout,
      ),
    );
  }

  @override
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) =>
      createBlackoutInput(ClosureInput.fromPeriod(period));

  @override
  Future<BlackoutPeriod> updateBlackout(
    BlackoutPeriod period, {
    bool preserveScope = false,
  }) async {
    final input = ClosureInput.fromPeriod(period);
    // Explicit null clears scope; preserveScope omits roomId to keep old scope.
    final body = _payload(input, includeRoomId: !preserveScope);
    return withRefresh(
      () => transport.request<BlackoutPeriod>(
        'patch',
        '/blackouts/${period.id}',
        body: body,
        parse: (b) {
          final saved = _parseBlackout(b);
          if (saved.id != period.id) {
            throw const FormatException('Blackout ID does not match request');
          }
          return saved;
        },
      ),
    );
  }

  @override
  Future<BlackoutPeriod> toggleBlackoutStatus(String id) {
    return withRefresh(
      () => transport.request<BlackoutPeriod>(
        'patch',
        '/blackouts/$id/toggle-status',
        body: {},
        parse: (b) {
          final saved = _parseBlackout(b);
          if (saved.id != id) {
            throw const FormatException('Blackout ID does not match request');
          }
          return saved;
        },
      ),
    );
  }

  @override
  Future<void> deleteBlackout(String id) {
    return withRefresh(
      () => transport.request<void>(
        'delete',
        '/blackouts/$id',
        parse: (b) {
          if (b is! Map ||
              b['deleted'] != true ||
              b['id'] is! String ||
              (b['id'] as String) != id) {
            throw const FormatException('Deletion was not confirmed');
          }
        },
      ),
    );
  }

  static BlackoutPeriod _parseBlackout(dynamic body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('Expected blackout object');
    }
    final id = body['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Blackout has no server ID');
    }
    final roomId = body['roomId'];
    if (roomId != null && (roomId is! String || roomId.trim().isEmpty)) {
      throw const FormatException('Blackout room ID is invalid');
    }
    final roomName = body['roomName'];
    if (roomId != null && (roomName is! String || roomName.trim().isEmpty)) {
      throw const FormatException('Blackout has no room label');
    }
    if (roomId == null && roomName != null && roomName is! String) {
      throw const FormatException('Blackout room label is invalid');
    }
    for (final key in const ['title', 'reason']) {
      final value = body[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Blackout field $key is missing');
      }
    }
    final startDate = body['startDate'];
    final endDate = body['endDate'];
    if (startDate is! String || endDate is! String) {
      throw const FormatException('Blackout dates are missing');
    }
    _validateRange(startDate, endDate);
    if (body['isActive'] is! bool) {
      throw const FormatException('Blackout isActive is invalid');
    }
    final createdBy = body['createdBy'];
    if (createdBy != null && createdBy is! String) {
      throw const FormatException('Blackout createdBy is invalid');
    }
    return BlackoutPeriod.fromJson(body);
  }
}

class ApiClientBlackoutApi implements BlackoutApi, RemoteApi {
  const ApiClientBlackoutApi();

  BlackoutService get _service => BlackoutService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<List<BlackoutPeriod>> getBlackouts() => _service.getBlackouts();
  @override
  Future<BlackoutPeriod> createBlackoutInput(ClosureInput input) =>
      _service.createBlackoutInput(input);
  @override
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) =>
      _service.createBlackout(period);
  @override
  Future<BlackoutPeriod> updateBlackout(
    BlackoutPeriod period, {
    bool preserveScope = false,
  }) => _service.updateBlackout(period, preserveScope: preserveScope);
  @override
  Future<BlackoutPeriod> toggleBlackoutStatus(String id) =>
      _service.toggleBlackoutStatus(id);
  @override
  Future<void> deleteBlackout(String id) => _service.deleteBlackout(id);
}
