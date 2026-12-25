import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/schedules/data/models/blackout_period.dart';

abstract class BlackoutApi {
  Future<List<BlackoutPeriod>> getBlackouts();
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period);
  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period);
  Future<BlackoutPeriod> toggleBlackoutStatus(String id);
  Future<void> deleteBlackout(String id);
}

/// Endpoint service for blackout periods over the shared transport.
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
        parse: (b) => (b as List<dynamic>)
            .map((e) => BlackoutPeriod.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Map<String, dynamic> _payload(BlackoutPeriod period) => {
    'roomId': period.roomId,
    'title': period.title,
    'reason': period.reason,
    'startDate': period.startDate.toUtc().toIso8601String(),
    'endDate': period.endDate.toUtc().toIso8601String(),
    'isActive': period.isActive,
    'createdBy': period.createdBy,
  };

  @override
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) {
    return withRefresh(
      () => transport.request<BlackoutPeriod>(
        'post',
        '/blackouts',
        body: _payload(period),
        parse: (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period) {
    return withRefresh(
      () => transport.request<BlackoutPeriod>(
        'patch',
        '/blackouts/${period.id}',
        body: _payload(period),
        parse: (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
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
        parse: (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<void> deleteBlackout(String id) {
    return withRefresh(
      () => transport.request<void>('delete', '/blackouts/$id', parse: (_) {}),
    );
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
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) =>
      _service.createBlackout(period);
  @override
  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period) =>
      _service.updateBlackout(period);
  @override
  Future<BlackoutPeriod> toggleBlackoutStatus(String id) =>
      _service.toggleBlackoutStatus(id);
  @override
  Future<void> deleteBlackout(String id) => _service.deleteBlackout(id);
}
