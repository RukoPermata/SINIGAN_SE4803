import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/notifications/data/models/app_notification.dart';

abstract class NotificationApi {
  Future<({List<AppNotification> items, int unreadCount})> getNotifications();
  Future<void> markNotificationRead(String id);
  Future<void> markAllNotificationsRead();
}

/// Endpoint service for in-app notifications over the shared transport.
class NotificationService implements NotificationApi {
  NotificationService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<({List<AppNotification> items, int unreadCount})> getNotifications() {
    return withRefresh(
      () => transport.request<({List<AppNotification> items, int unreadCount})>(
        'get',
        '/notifications',
        parse: (b) {
          final map = b as Map<String, dynamic>;
          final items = (map['items'] as List<dynamic>? ?? [])
              .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
              .toList();
          final unreadCount = (map['unreadCount'] as num?)?.toInt() ?? 0;
          return (items: items, unreadCount: unreadCount);
        },
      ),
    );
  }

  @override
  Future<void> markNotificationRead(String id) {
    return withRefresh(
      () => transport.request<void>(
        'patch',
        '/notifications/$id/read',
        body: {},
        parse: (_) {},
      ),
    );
  }

  @override
  Future<void> markAllNotificationsRead() {
    return withRefresh(
      () => transport.request<void>(
        'patch',
        '/notifications/read-all',
        body: {},
        parse: (_) {},
      ),
    );
  }
}

class ApiClientNotificationApi implements NotificationApi, RemoteApi {
  const ApiClientNotificationApi();

  NotificationService get _service => NotificationService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<({List<AppNotification> items, int unreadCount})> getNotifications() =>
      _service.getNotifications();
  @override
  Future<void> markNotificationRead(String id) =>
      _service.markNotificationRead(id);
  @override
  Future<void> markAllNotificationsRead() =>
      _service.markAllNotificationsRead();
}
