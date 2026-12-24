import 'package:get/get.dart';

import '../../auth/controllers/auth_store.dart';
import '../../auth/data/auth_service.dart';
import '../../shared/data/repositories/session_repository.dart';
import '../controllers/student_profile_view_model.dart';

/// Constructor-injected factory for the student profile ViewModel. The
/// production source reads [AuthStore] and talks to the auth API; tests pass
/// their own [AuthApi] fake or session generation.
class ProfileBinding {
  const ProfileBinding._();

  static StudentProfileViewModel controller({AuthApi? authApi}) {
    final api = authApi ?? _registeredAuthApi();
    return StudentProfileViewModel(
      readProfile: () => AuthStore.instance.currentUser,
      fetchProfile: () => SessionRepository.refreshConfirmedProfile(
        AuthStore.instance.currentUser,
        api: api,
      ),
      savePreferences: (enabled) async {
        final confirmed = await SessionRepository.saveConfirmedPreference(
          AuthStore.instance.currentUser,
          enabled,
          api: api,
        );
        if (confirmed != null) {
          AuthStore.instance.currentUser = confirmed;
          AuthStore.instance.update();
        }
        // Echo the previous value when nothing was confirmed so the VM
        // reports the refusal without mutating the verified quota.
        return confirmed ?? AuthStore.instance.currentUser!;
      },
    );
  }

  static AuthApi _registeredAuthApi() => Get.isRegistered<AuthApi>()
      ? Get.find<AuthApi>()
      : const ApiClientAuthApi();
}
