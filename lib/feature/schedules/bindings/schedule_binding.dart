import '../../../data/repositories/schedule_repository.dart';
import '../controllers/schedule_management_controller.dart';

/// Wires the schedule management controller to the shared repositories.
class ScheduleBinding {
  const ScheduleBinding._();

  static ScheduleRepository register() => ScheduleRepository.instance;

  static ScheduleManagementController managementController() =>
      ScheduleManagementController();
}
