import 'booking_repository.dart';
import 'notification_repository.dart';
import 'room_repository.dart';
import 'schedule_repository.dart';

/// Tears down the account-scoped caches when a session ends.
///
/// Each owner keeps its own confirmed records, so this only asks them to drop
/// them: rooms and schedules also remove their local cache key, while the
/// notification list lives in memory for the session only. Nothing here reads
/// or writes a record; it is the single place logout and an expired session
/// clear private state.
class AccountScope {
  const AccountScope._();

  /// Drops every confirmed account cache and its persisted copy.
  static Future<void> clear() async {
    await RoomRepository.instance.clear();
    await ScheduleRepository.instance.clear();
    await BookingRepository.instance.clear();
    NotificationRepository.instance.clear();
  }
}
