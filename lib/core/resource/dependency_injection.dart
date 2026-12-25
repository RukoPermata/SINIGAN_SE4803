import 'package:get/get.dart';

import '../../config/routes/app_routes.dart';
import '../../data/repositories/availability_invalidation.dart';
import '../../data/repositories/notification_repository.dart';
import '../../data/repositories/sync_coordinator.dart';
import '../../feature/bookings/bindings/booking_binding.dart';
import '../../feature/rooms/bindings/room_binding.dart';
import '../../feature/schedules/bindings/schedule_binding.dart';
import '../../data/repositories/session_repository.dart';

/// Registers the resource owners on the GetX container and redirects to login
/// when the session is invalidated.
///
/// Every owner is a repository: `SessionRepository` owns identity,
/// `RoomRepository` the catalog, `ScheduleRepository` classes and closures,
/// `BookingRepository` bookings, `NotificationRepository` notifications and
/// `SyncCoordinator` their independent reads. Feature bindings compose the
/// route ViewModels from those owners.
class DependencyInjection extends Bindings {
  @override
  void dependencies() {
    Get.put<SessionRepository>(SessionRepository.instance, permanent: true);
    Get.put<SyncCoordinator>(SyncCoordinator.instance, permanent: true);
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
