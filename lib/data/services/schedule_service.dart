import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/schedules/data/models/regular_schedule.dart';

abstract class ScheduleApi {
  Future<List<RegularSchedule>> getSchedules();
  Future<RegularSchedule> createSchedule(RegularSchedule schedule);
  Future<RegularSchedule> updateSchedule(RegularSchedule schedule);
  Future<RegularSchedule> toggleScheduleStatus(String id);
  Future<void> deleteSchedule(String id);
}

/// Endpoint service for regular class schedules over the shared transport.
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
        parse: (b) => (b as List<dynamic>)
            .map((e) => RegularSchedule.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Map<String, dynamic> _payload(RegularSchedule schedule) => {
    'roomId': schedule.roomId,
    'courseCode': schedule.courseCode,
    'courseName': schedule.courseName,
    'lecturerName': schedule.lecturerName,
    'classGroup': schedule.classGroup,
    'dayOfWeek': schedule.dayOfWeek,
    'startTime': schedule.startTime,
    'endTime': schedule.endTime,
    'semester': schedule.semester,
    'isActive': schedule.isActive,
  };

  @override
  Future<RegularSchedule> createSchedule(RegularSchedule schedule) {
    return withRefresh(
      () => transport.request<RegularSchedule>(
        'post',
        '/schedules',
        body: _payload(schedule),
        parse: (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<RegularSchedule> updateSchedule(RegularSchedule schedule) {
    return withRefresh(
      () => transport.request<RegularSchedule>(
        'patch',
        '/schedules/${schedule.id}',
        body: _payload(schedule),
        parse: (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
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
        parse: (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<void> deleteSchedule(String id) {
    return withRefresh(
      () => transport.request<void>('delete', '/schedules/$id', parse: (_) {}),
    );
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
