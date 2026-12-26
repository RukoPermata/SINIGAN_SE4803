import 'package:get/get.dart';

import '../../../data/repositories/schedule_repository.dart';
import '../controllers/schedule_management_controller.dart';

/// Registers the schedule ViewModels in the GetX container.
class ScheduleBinding {
  const ScheduleBinding._();

  static ScheduleRepository register() => ScheduleRepository.instance;

  /// Registers the admin schedule management controller for the shell.
  static ScheduleManagementController registerManagement() {
    if (Get.isRegistered<ScheduleManagementController>()) {
      return Get.find<ScheduleManagementController>();
    }
    final controller = ScheduleManagementController();
    Get.put<ScheduleManagementController>(controller, permanent: true);
    return controller;
  }
}
