import 'package:get/get.dart';

import 'booking_repository.dart';
import 'notification_repository.dart';
import 'room_repository.dart';
import 'schedule_repository.dart';
import 'session_repository.dart';

/// Coordinates the authenticated reads of every resource owner.
///
/// Each resource loads independently, so one failed endpoint (for example
/// notifications) never blocks the catalog, schedules or history. Failures are
/// recorded per resource key and [retryFailedReads] reloads only those. No
/// resource keeps a second copy of the data: this only sequences the owners'
/// own reads.
class SyncCoordinator extends GetxController {
  SyncCoordinator({
    RoomRepository? rooms,
    ScheduleRepository? schedules,
    BookingRepository? bookings,
    NotificationRepository? notifications,
  }) : _rooms = rooms ?? RoomRepository.instance,
       _schedules = schedules ?? ScheduleRepository.instance,
       _bookings = bookings ?? BookingRepository.instance,
       _notifications = notifications ?? NotificationRepository.instance;

  final RoomRepository _rooms;
  final ScheduleRepository _schedules;
  final BookingRepository _bookings;
  final NotificationRepository _notifications;

  static SyncCoordinator? _instance;

  /// Registers the single coordinator in the GetX container.
  static SyncCoordinator get instance {
    if (Get.isRegistered<SyncCoordinator>()) {
      return Get.find<SyncCoordinator>();
    }
    final coordinator = _instance ??= SyncCoordinator();
    Get.put<SyncCoordinator>(coordinator, permanent: true);
    return coordinator;
  }

  static const _readRooms = 'rooms';
  static const _readSchedules = 'schedules';
  static const _readBlackouts = 'blackouts';
  static const _readBookings = 'bookings';
  static const _readNotifications = 'notifications';
  static const _allReads = [
    _readRooms,
    _readSchedules,
    _readBlackouts,
    _readBookings,
    _readNotifications,
  ];

  /// Resource keys whose last read failed; a retry reloads only these.
  final Set<String> _failedReads = {};

  bool get hasFailedReads => _failedReads.isNotEmpty;

  /// The resource keys that failed in the last sync, for diagnostics.
  Set<String> get failedReads => Set.unmodifiable(_failedReads);

  /// Forgets recorded failures (tests).
  void clearForTest() {
    _failedReads.clear();
    update();
  }

  /// Loads every resource from the server, each one independently.
  Future<void> syncFromServer() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return;
    final session = SessionRepository.generation;
    _failedReads.clear();
    await _loadReads(_allReads, session);
  }

  /// Retries only the reads that failed in the last sync.
  Future<void> retryFailedReads() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return;
    if (_failedReads.isEmpty) return;
    final session = SessionRepository.generation;
    final targets = List<String>.of(_failedReads);
    await _loadReads(targets, session);
  }

  Future<void> _loadReads(List<String> targets, int session) async {
    Future<void> read(String key, Future<bool> Function() call) async {
      try {
        if (!await call()) throw StateError('$key read failed');
        if (SessionRepository.isCurrent(session)) _failedReads.remove(key);
      } catch (_) {
        if (SessionRepository.isCurrent(session)) _failedReads.add(key);
      }
    }

    await Future.wait<void>([
      if (targets.contains(_readRooms)) read(_readRooms, _rooms.refreshRooms),
      if (targets.contains(_readSchedules))
        read(_readSchedules, _schedules.refreshSchedules),
      if (targets.contains(_readBlackouts))
        read(_readBlackouts, _schedules.refreshBlackouts),
      if (targets.contains(_readBookings))
        read(_readBookings, _bookings.refreshBookings),
      if (targets.contains(_readNotifications))
        read(_readNotifications, _notifications.refreshNotifications),
    ]);
    if (SessionRepository.isCurrent(session)) update();
  }
}
