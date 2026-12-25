import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/schedules/data/models/regular_schedule.dart';

abstract class ScheduleApi {
  Future<List<RegularSchedule>> getSchedules();

  /// ID-free create; the server assigns the row ID and room label.
  Future<RegularSchedule> createScheduleInput(ClassInput input);

  /// Legacy call forward.
  Future<RegularSchedule> createSchedule(RegularSchedule schedule);

  Future<RegularSchedule> updateSchedule(RegularSchedule schedule);
  Future<RegularSchedule> toggleScheduleStatus(String id);
  Future<void> deleteSchedule(String id);
}

/// Endpoint service for regular class schedules over the shared transport.
///
/// Responses are validated before returning: saved rows must carry a server
/// ID and every class field, updates and toggles must echo the requested ID,
/// and deletes must confirm `{deleted: true, id}`.
class ScheduleService implements ScheduleApi {
  ScheduleService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<List<RegularSchedule>> getSchedules() {
    return withRefresh(
      () => transport.request<List<RegularSchedule>>(
        'get',
        '/schedules',
        parse: (b) {
          if (b is! List) {
            throw const FormatException('Expected schedule list');
          }
          return b.map(_parseSchedule).toList();
        },
      ),
    );
  }

  static Map<String, dynamic> _payload(ClassInput input) => {
    'roomId': input.roomId,
    'courseCode': input.courseCode,
    'courseName': input.courseName,
    'lecturerName': input.lecturerName,
    'classGroup': input.classGroup,
    'dayOfWeek': input.dayOfWeek,
    'startTime': input.startTime,
    'endTime': input.endTime,
    'semester': input.semester,
    'isActive': input.isActive,
  };

  @override
  Future<RegularSchedule> createScheduleInput(ClassInput input) {
    return withRefresh(
      () => transport.request<RegularSchedule>(
        'post',
        '/schedules',
        body: _payload(input),
        parse: _parseSchedule,
      ),
    );
  }

  @override
  Future<RegularSchedule> createSchedule(RegularSchedule schedule) =>
      createScheduleInput(ClassInput.fromSchedule(schedule));

  @override
  Future<RegularSchedule> updateSchedule(RegularSchedule schedule) {
    return withRefresh(
      () => transport.request<RegularSchedule>(
        'patch',
        '/schedules/${schedule.id}',
        body: _payload(ClassInput.fromSchedule(schedule)),
        parse: (b) {
          final saved = _parseSchedule(b);
          if (saved.id != schedule.id) {
            throw const FormatException('Schedule ID does not match request');
          }
          return saved;
        },
      ),
    );
  }

  @override
  Future<RegularSchedule> toggleScheduleStatus(String id) {
    return withRefresh(
      () => transport.request<RegularSchedule>(
        'patch',
        '/schedules/$id/toggle-status',
        body: {},
        parse: (b) {
          final saved = _parseSchedule(b);
          if (saved.id != id) {
            throw const FormatException('Schedule ID does not match request');
          }
          return saved;
        },
      ),
    );
  }

  @override
  Future<void> deleteSchedule(String id) {
    return withRefresh(
      () => transport.request<void>(
        'delete',
        '/schedules/$id',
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

  static RegularSchedule _parseSchedule(dynamic body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('Expected schedule object');
    }
    final id = body['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Schedule has no server ID');
    }
    final roomId = body['roomId'];
    if (roomId is! String || roomId.trim().isEmpty) {
      throw const FormatException('Schedule has no room ID');
    }
    final roomName = body['roomName'];
    if (roomName is! String || roomName.trim().isEmpty) {
      throw const FormatException('Schedule has no room label');
    }
    for (final key in const [
      'courseCode',
      'courseName',
      'lecturerName',
      'classGroup',
      'startTime',
      'endTime',
      'semester',
    ]) {
      final value = body[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Schedule field $key is missing');
      }
    }
    final dayOfWeek = body['dayOfWeek'];
    if (dayOfWeek is! num ||
        dayOfWeek != dayOfWeek.toInt() ||
        dayOfWeek < 1 ||
        dayOfWeek > 7) {
      throw const FormatException('Schedule dayOfWeek is invalid');
    }
    if (body['isActive'] is! bool) {
      throw const FormatException('Schedule isActive is invalid');
    }
    return RegularSchedule.fromJson(body);
  }
}

class ApiClientScheduleApi implements ScheduleApi, RemoteApi {
  const ApiClientScheduleApi();

  ScheduleService get _service => ScheduleService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<List<RegularSchedule>> getSchedules() => _service.getSchedules();
  @override
  Future<RegularSchedule> createScheduleInput(ClassInput input) =>
      _service.createScheduleInput(input);
  @override
  Future<RegularSchedule> createSchedule(RegularSchedule schedule) =>
      _service.createSchedule(schedule);
  @override
  Future<RegularSchedule> updateSchedule(RegularSchedule schedule) =>
      _service.updateSchedule(schedule);
  @override
  Future<RegularSchedule> toggleScheduleStatus(String id) =>
      _service.toggleScheduleStatus(id);
  @override
  Future<void> deleteSchedule(String id) => _service.deleteSchedule(id);
}
