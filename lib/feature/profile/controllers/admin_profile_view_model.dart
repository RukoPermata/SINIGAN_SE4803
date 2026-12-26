import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../data/models/user_profile.dart';

/// Admin profile state: shows only confirmed profile fields and delegates
/// logout through the injected callback.
class AdminProfileViewModel extends GetxController with ReactiveRevision {
  AdminProfileViewModel({required this.readProfile, required this.logout});

  final UserProfile? Function() readProfile;
  final Future<void> Function() logout;

  UserProfile? get profile => readProfile();
  String get name => profile?.name ?? '';
  String get adminId => profile?.identityNumber ?? '';
  String get unit => profile?.unit ?? '-';
  String get initials => profile?.initials ?? 'AD';
}
