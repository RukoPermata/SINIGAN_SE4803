import 'package:get/get.dart';

import '../../config/routes/app_routes.dart';
import '../../data/repositories/availability_invalidation.dart';
import '../../feature/bookings/bindings/booking_binding.dart';
import '../../feature/rooms/bindings/room_binding.dart';
import '../../feature/schedules/bindings/schedule_binding.dart';
import '../../feature/auth/controllers/auth_store.dart';
import '../../data/mock_data_store.dart';
import '../../data/repositories/notification_repository.dart';
import '../../data/repositories/session_repository.dart';

/// Registers the stores on the GetX container and redirects to login when the
/// session is invalidated.
class DependencyInjection extends Bindings {
  @override
  void dependencies() {
    Get.put<AuthStore>(AuthStore.instance, permanent: true);
    Get.put<MockDataStore>(MockDataStore.instance, permanent: true);
    Get.put<NotificationRepository>(
      NotificationRepository.instance,
      permanent: true,
    );
    RoomBinding.register();
    ScheduleBinding.register();
    BookingBinding.registerBookings();
    AvailabilityInvalidation.register();
    SessionRepository.onInvalidated = () {
      final navigator = Get.key.currentState;
      if (navigator == null || !navigator.mounted) return;
      if (Get.currentRoute != AppRoutes.login) Get.offAllNamed(AppRoutes.login);
    };
  }
}
