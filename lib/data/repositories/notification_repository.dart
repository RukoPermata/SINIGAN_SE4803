import 'package:get/get.dart';

import '../../config/network/api_transport.dart';
import '../../feature/notifications/data/models/app_notification.dart';
import '../services/notification_service.dart';
import 'session_repository.dart';

/// Single owner of the account-scoped notification list and its mark-read
/// mutations.
///
/// The reads are independent of every other resource: a failed
/// `GET /notifications` never blocks the catalog, schedules or history, and a
/// retry reloads only what failed. Nothing renders an inbox yet, so this only
/// preserves the existing account-scoped reads (SPEC-session: "Existing
/// notification reads are account-scoped and independent of login").
///
/// Notifications are not cached on disk: the list is private to the signed-in
/// account, so it lives in memory for the session only and is dropped when the
/// session ends.
class NotificationRepository extends GetxController {
  NotificationRepository({NotificationApi? api}) : _apiOverride = api;

  final NotificationApi? _apiOverride;

  static NotificationRepository? _instance;

  /// Registers the single owner in the GetX container.
  static NotificationRepository get instance {
    if (Get.isRegistered<NotificationRepository>()) {
      return Get.find<NotificationRepository>();
    }
    final repository = _instance ??= NotificationRepository();
    Get.put<NotificationRepository>(repository, permanent: true);
    return repository;
  }

  NotificationApi get _api => _apiOverride ?? Get.find<NotificationApi>();

  List<AppNotification> _notifications = [];
  int _unreadNotificationCount = 0;
  bool _confirmed = false;
  bool _failed = false;

  /// The account's notifications, newest first as the server sent them.
  List<AppNotification> get notifications => List.unmodifiable(_notifications);

  /// Unread notifications counted by the server for this account.
  int get unreadNotificationCount => _unreadNotificationCount;

  /// True once a server read confirmed the list for this session.
  bool get notificationsConfirmed => _confirmed;

  /// True when the last notification read failed and nothing newer succeeded.
  bool get notificationsFailed => _failed;

  /// Reloads the notification list; a failed read keeps the cache and marks it
  /// for retry without touching any other resource.
  Future<bool> refreshNotifications() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return false;
    final session = SessionRepository.generation;
    try {
      final result = await _api.getNotifications();
      if (!SessionRepository.isCurrent(session)) return false;
      _notifications = List.of(result.items);
      _unreadNotificationCount = result.unreadCount;
      _confirmed = true;
      _failed = false;
      update();
      return true;
    } catch (_) {
      if (SessionRepository.isCurrent(session)) {
        _failed = true;
        update();
      }
      return false;
    }
  }

  /// Marks one notification read after the server confirms it.
  ///
  /// A refusal propagates and leaves the row unread, so the count never claims
  /// a state the server did not confirm. A reply that lands after the session
  /// moved on is discarded.
  Future<void> markNotificationRead(String id) async {
    _requireServerSession();
    final session = SessionRepository.generation;
    await _api.markNotificationRead(id);
    if (!SessionRepository.isCurrent(session)) return;
    final index = _notifications.indexWhere((n) => n.id == id);
    if (index == -1 || _notifications[index].isRead) return;
    final next = List.of(_notifications);
    next[index] = next[index].copyWith(isRead: true);
    _notifications = next;
    if (_unreadNotificationCount > 0) _unreadNotificationCount--;
    update();
  }

  /// Marks every notification read after the server confirms it.
  Future<void> markAllNotificationsRead() async {
    _requireServerSession();
    final session = SessionRepository.generation;
    await _api.markAllNotificationsRead();
    if (!SessionRepository.isCurrent(session)) return;
    if (_notifications.every((n) => n.isRead) &&
        _unreadNotificationCount == 0) {
      return;
    }
    _notifications = [
      for (final n in _notifications)
        if (n.isRead) n else n.copyWith(isRead: true),
    ];
    _unreadNotificationCount = 0;
    update();
  }

  /// Drops the list when the session ends.
  void clear() {
    _notifications = [];
    _unreadNotificationCount = 0;
    _confirmed = false;
    _failed = false;
    update();
  }

  /// Clears memory without touching any other owner (tests).
  void clearForTest() => clear();

  void _requireServerSession() {
    if (!SessionRepository.instance.isAuthenticatedWithServer) {
      throw ApiException(
        'A confirmed server session is required to change notifications',
        kind: ApiErrorKind.offline,
      );
    }
  }
}
