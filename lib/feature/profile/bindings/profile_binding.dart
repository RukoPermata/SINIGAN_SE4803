import 'package:get/get.dart';

import '../../auth/data/auth_service.dart';
import '../../../data/repositories/session_repository.dart';
import '../controllers/admin_profile_view_model.dart';
import '../controllers/student_profile_view_model.dart';

/// Registers the profile ViewModels in the GetX container.
///
/// The production source reads [SessionRepository] and talks to the auth API;
/// tests register their own [AuthApi] fake before the shell mounts.
class ProfileBinding {
  const ProfileBinding._();

  /// Registers the student profile controller for the signed-in account.
  static void registerStudent({AuthApi? authApi}) {
    final api = authApi ?? _registeredAuthApi();
    Get.put<StudentProfileViewModel>(
      StudentProfileViewModel(
        readProfile: () => SessionRepository.instance.currentUser,
        fetchProfile: () => SessionRepository.refreshConfirmedProfile(
          SessionRepository.instance.currentUser,
          api: api,
        ),
        savePreferences: (enabled) async {
          final confirmed = await SessionRepository.saveConfirmedPreference(
            SessionRepository.instance.currentUser,
            enabled,
            api: api,
          );
          if (confirmed != null) {
            SessionRepository.instance.currentUser = confirmed;
            SessionRepository.instance.update();
          }
          // Echo the previous value when nothing was confirmed so the VM
          // reports the refusal without mutating the verified quota.
          return confirmed ?? SessionRepository.instance.currentUser!;
        },
      ),
      permanent: true,
    );
  }

  /// Registers the admin profile controller for the signed-in account.
  static void registerAdmin() {
    Get.put<AdminProfileViewModel>(
      AdminProfileViewModel(
        readProfile: () => SessionRepository.instance.currentUser,
        logout: SessionRepository.instance.logout,
      ),
      permanent: true,
    );
  }

  static AuthApi _registeredAuthApi() => Get.isRegistered<AuthApi>()
      ? Get.find<AuthApi>()
      : const ApiClientAuthApi();
}
