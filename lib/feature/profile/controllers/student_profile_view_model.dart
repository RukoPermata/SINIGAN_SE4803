import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../data/models/user_profile.dart';
import '../../../data/repositories/session_repository.dart';

/// Student profile state: shows only confirmed server fields and saves the
/// notification preference through the captured session.
///
/// State is reactive ([Rx]) so the view observes it with `Obx`.
class StudentProfileViewModel extends GetxController with ReactiveRevision {
  StudentProfileViewModel({
    required this.readProfile,
    required this.fetchProfile,
    required this.savePreferences,
    int Function()? sessionGeneration,
  }) : _sessionGeneration = sessionGeneration ?? _currentSession;

  final UserProfile? Function() readProfile;
  final Future<UserProfile?> Function() fetchProfile;
  final Future<UserProfile> Function(bool enabled) savePreferences;
  final int Function() _sessionGeneration;

  static int _currentSession() => SessionRepository.generation;

  final Rxn<UserProfile> _profile = Rxn<UserProfile>();
  final RxBool _isSaving = false.obs;
  final RxBool _isLoading = false.obs;
  final RxnString _errorMessage = RxnString();

  UserProfile? get profile => _profile.value ?? readProfile();
  MonthlyQuota? get quota => profile?.quota;
  bool get isSaving => _isSaving.value;
  bool get isLoading => _isLoading.value;
  String? get errorMessage => _errorMessage.value;

  Future<void> load() async {
    final session = _sessionGeneration();
    _isLoading.value = true;
    _errorMessage.value = null;
    try {
      final fetched = await fetchProfile();
      if (!_isCurrent(session)) return;
      if (fetched != null) {
        _profile.value = SessionRepository.mergeConfirmed(profile, fetched);
      }
    } catch (error) {
      if (!_isCurrent(session)) return;
      _errorMessage.value = error.toString();
    } finally {
      if (_isCurrent(session)) {
        _isLoading.value = false;
      }
    }
  }

  /// Returns true when the server confirmed the new preference value.
  Future<bool> setNotificationsEnabled(bool enabled) async {
    if (_isSaving.value) return false;
    final session = _sessionGeneration();
    final before = profile;
    _isSaving.value = true;
    _errorMessage.value = null;
    try {
      final updated = await savePreferences(enabled);
      if (!_isCurrent(session)) return false;
      _profile.value = SessionRepository.mergeConfirmed(before, updated);
      return _profile.value?.notificationsEnabled == enabled;
    } catch (error) {
      if (!_isCurrent(session)) return false;
      _errorMessage.value = error.toString();
      return false;
    } finally {
      if (_isCurrent(session)) {
        _isSaving.value = false;
      }
    }
  }

  bool _isCurrent(int session) =>
      _sessionGeneration() == session && SessionRepository.isCurrent(session);
}
