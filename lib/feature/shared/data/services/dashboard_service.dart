import '../../../../config/network/api_client.dart';
import '../../../../config/network/api_transport.dart';

abstract class DashboardApi {
  Future<Map<String, dynamic>> getDashboardStats();
}

/// Endpoint service for admin dashboard aggregates over the shared transport.
class DashboardService implements DashboardApi {
  DashboardService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<Map<String, dynamic>> getDashboardStats() {
    return withRefresh(
      () => transport.request<Map<String, dynamic>>(
        'get',
        '/dashboard/stats',
        parse: (b) => b as Map<String, dynamic>,
      ),
    );
  }
}

class ApiClientDashboardApi implements DashboardApi, RemoteApi {
  const ApiClientDashboardApi();

  DashboardService get _service => DashboardService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<Map<String, dynamic>> getDashboardStats() =>
      _service.getDashboardStats();
}
