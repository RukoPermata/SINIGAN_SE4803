import 'package:get/get.dart';

import '../../auth/data/auth_service.dart';
import '../../../data/repositories/session_repository.dart';
import '../controllers/student_profile_view_model.dart';

/// Constructor-injected factory for the student profile ViewModel. The
/// production source reads [SessionRepository] and talks to the auth API;
/// tests pass their own [AuthApi] fake or session generation.
class ProfileBinding {
  const ProfileBinding._();

  static StudentProfileViewModel controller({AuthApi? authApi}) {
    final api = authApi ?? _registeredAuthApi();
    return StudentProfileViewModel(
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
    );
  }

  static AuthApi _registeredAuthApi() => Get.isRegistered<AuthApi>()
      ? Get.find<AuthApi>()
      : const ApiClientAuthApi();
}
