import 'package:get/get.dart';

import '../feature/auth/data/auth_service.dart';
import 'services/availability_service.dart';
import 'services/blackout_service.dart';
import 'services/booking_service.dart';
import 'services/dashboard_service.dart';
import 'services/notification_service.dart';
import 'services/room_service.dart';
import 'services/schedule_service.dart';

/// Composite data port for offline fakes: one object implements every resource
/// port, while production registers each adapter separately.
abstract class DataApi
    implements
        RoomApi,
        ScheduleApi,
        BlackoutApi,
        AvailabilityApi,
        BookingApi,
        NotificationApi,
        DashboardApi {}

/// Registers the production adapters once. Tests bind fakes with
/// [registerDataApi], so production and tests share one wiring path.
void registerProductionServices({bool force = false}) {
  _put<AuthApi>(const ApiClientAuthApi(), force);
  _put<RoomApi>(const ApiClientRoomApi(), force);
  _put<ScheduleApi>(const ApiClientScheduleApi(), force);
  _put<BlackoutApi>(const ApiClientBlackoutApi(), force);
  _put<AvailabilityApi>(const ApiClientAvailabilityApi(), force);
  _put<BookingApi>(const ApiClientBookingApi(), force);
  _put<NotificationApi>(const ApiClientNotificationApi(), force);
  _put<DashboardApi>(const ApiClientDashboardApi(), force);
}

void _put<T>(T api, bool force) {
  if (force && Get.isRegistered<T>()) Get.delete<T>(force: true);
  if (!Get.isRegistered<T>()) Get.put<T>(api, permanent: true);
}

/// Registers [api] under every data port so stores resolve one fake object.
void registerDataApi(DataApi api) {
  _put<RoomApi>(api, true);
  _put<ScheduleApi>(api, true);
  _put<BlackoutApi>(api, true);
  _put<AvailabilityApi>(api, true);
  _put<BookingApi>(api, true);
  _put<NotificationApi>(api, true);
  _put<DashboardApi>(api, true);
}

/// Replaces the registered auth adapter; tests bind their fake here.
void bindAuthApi(AuthApi api) => _put<AuthApi>(api, true);
