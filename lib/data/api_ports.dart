import 'package:get/get.dart';

import 'api_client.dart';
import '../models/app_notification.dart';
import '../models/blackout_period.dart';
import '../models/booking.dart';
import '../models/regular_schedule.dart';
import '../models/room.dart';
import '../models/user_profile.dart';

/// Auth operations injected into the stores. [ApiClient] is the production
/// implementation; widget tests bind a fake so no network is touched.
abstract class AuthApi {
  Future<Map<String, dynamic>> login(String identity, String password);
  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  });
  Future<void> logout(String? refreshToken, {String? accessToken});
  Future<UserProfile> getMe();
  Future<UserProfile> updatePreferences(bool notificationsEnabled);
}

/// Data operations injected into [MockDataStore]. Kept nullable per method so
/// the store can run fully offline without a server.
abstract class DataApi {
  Future<List<Room>> getRooms();
  Future<Room> createRoom(Room room);
  Future<Room> updateRoom(Room room);
  Future<Room> toggleRoomStatus(String id);
  Future<void> deleteRoom(String id);

  Future<List<RegularSchedule>> getSchedules();
  Future<RegularSchedule> createSchedule(RegularSchedule schedule);
  Future<RegularSchedule> updateSchedule(RegularSchedule schedule);
  Future<RegularSchedule> toggleScheduleStatus(String id);
  Future<void> deleteSchedule(String id);

  Future<List<BlackoutPeriod>> getBlackouts();
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period);
  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period);
  Future<BlackoutPeriod> toggleBlackoutStatus(String id);
  Future<void> deleteBlackout(String id);

  Future<List<Booking>> getBookings();
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  });
  Future<Booking> approveBooking(String id);
  Future<Booking> rejectBooking(String id, String reason);
  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  });
  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  });

  Future<({List<AppNotification> items, int unreadCount})> getNotifications();
  Future<void> markNotificationRead(String id);
  Future<void> markAllNotificationsRead();
  Future<Map<String, dynamic>> getDashboardStats();
}

/// Production adapter: everything delegates to the singleton GetConnect client.
class ApiClientAuthApi implements AuthApi {
  const ApiClientAuthApi();

  ApiClient get _c => ApiClient.instance;

  @override
  Future<Map<String, dynamic>> login(String identity, String password) =>
      _c.login(identity, password);

  @override
  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) => _c.register(
    name: name,
    identityNumber: identityNumber,
    email: email,
    password: password,
    role: role,
  );

  @override
  Future<void> logout(String? refreshToken, {String? accessToken}) =>
      _c.logout(refreshToken, accessToken: accessToken);

  @override
  Future<UserProfile> getMe() => _c.getMe();

  @override
  Future<UserProfile> updatePreferences(bool notificationsEnabled) =>
      _c.updatePreferences(notificationsEnabled);
}

class ApiClientDataApi implements DataApi {
  const ApiClientDataApi();

  ApiClient get _c => ApiClient.instance;

  @override
  Future<List<Room>> getRooms() => _c.getRooms();
  @override
  Future<Room> createRoom(Room room) => _c.createRoom(room);
  @override
  Future<Room> updateRoom(Room room) => _c.updateRoom(room);
  @override
  Future<Room> toggleRoomStatus(String id) => _c.toggleRoomStatus(id);
  @override
  Future<void> deleteRoom(String id) => _c.deleteRoom(id);

  @override
  Future<List<RegularSchedule>> getSchedules() => _c.getSchedules();
  @override
  Future<RegularSchedule> createSchedule(RegularSchedule schedule) =>
      _c.createSchedule(schedule);
  @override
  Future<RegularSchedule> updateSchedule(RegularSchedule schedule) =>
      _c.updateSchedule(schedule);
  @override
  Future<RegularSchedule> toggleScheduleStatus(String id) =>
      _c.toggleScheduleStatus(id);
  @override
  Future<void> deleteSchedule(String id) => _c.deleteSchedule(id);

  @override
  Future<List<BlackoutPeriod>> getBlackouts() => _c.getBlackouts();
  @override
  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) =>
      _c.createBlackout(period);
  @override
  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period) =>
      _c.updateBlackout(period);
  @override
  Future<BlackoutPeriod> toggleBlackoutStatus(String id) =>
      _c.toggleBlackoutStatus(id);
  @override
  Future<void> deleteBlackout(String id) => _c.deleteBlackout(id);

  @override
  Future<List<Booking>> getBookings() => _c.getBookings();
  @override
  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) => _c.createBooking(
    roomId: roomId,
    date: date,
    startTime: startTime,
    endTime: endTime,
    purpose: purpose,
  );
  @override
  Future<Booking> approveBooking(String id) => _c.approveBooking(id);
  @override
  Future<Booking> rejectBooking(String id, String reason) =>
      _c.rejectBooking(id, reason);
  @override
  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  }) => _c.updateBookingPhotos(
    id,
    beforePhotoUrl: beforePhotoUrl,
    afterPhotoUrl: afterPhotoUrl,
  );
  @override
  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  }) => _c.inspectBooking(
    id,
    inspectionStatus: inspectionStatus,
    inspectionNotes: inspectionNotes,
  );

  @override
  Future<({List<AppNotification> items, int unreadCount})> getNotifications() =>
      _c.getNotifications();
  @override
  Future<void> markNotificationRead(String id) => _c.markNotificationRead(id);
  @override
  Future<void> markAllNotificationsRead() => _c.markAllNotificationsRead();
  @override
  Future<Map<String, dynamic>> getDashboardStats() => _c.getDashboardStats();
}

/// Registers the production adapters once. Tests call the same entry with
/// fakes, so production and direct mounts share one wiring path.
void registerProductionServices() {
  if (!Get.isRegistered<AuthApi>()) {
    Get.put<AuthApi>(const ApiClientAuthApi(), permanent: true);
  }
  if (!Get.isRegistered<DataApi>()) {
    Get.put<DataApi>(const ApiClientDataApi(), permanent: true);
  }
}
