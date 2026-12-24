import 'package:get/get.dart';

import '../../shared/data/models/user_profile.dart';
import '../../shared/data/repositories/session_repository.dart';

/// Student profile state: shows only confirmed server fields and saves the
/// notification preference through the captured session.
class StudentProfileViewModel extends GetxController {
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

  UserProfile? _profile;
  bool _isSaving = false;
  bool _isLoading = false;
  String? _errorMessage;

  UserProfile? get profile => _profile ?? readProfile();
  MonthlyQuota? get quota => profile?.quota;
  bool get isSaving => _isSaving;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> load() async {
    final session = _sessionGeneration();
    _isLoading = true;
    _errorMessage = null;
    update();
    try {
      final fetched = await fetchProfile();
      if (!_isCurrent(session)) return;
      if (fetched != null) {
        _profile = SessionRepository.mergeConfirmed(profile, fetched);
      }
    } catch (error) {
      if (!_isCurrent(session)) return;
      _errorMessage = error.toString();
    } finally {
      if (_isCurrent(session)) {
        _isLoading = false;
        update();
      }
    }
  }

  /// Returns true when the server confirmed the new preference value.
  Future<bool> setNotificationsEnabled(bool enabled) async {
    if (_isSaving) return false;
    final session = _sessionGeneration();
    final before = profile;
    _isSaving = true;
    _errorMessage = null;
    update();
    try {
      final updated = await savePreferences(enabled);
      if (!_isCurrent(session)) return false;
      _profile = SessionRepository.mergeConfirmed(before, updated);
      return _profile?.notificationsEnabled == enabled;
    } catch (error) {
      if (!_isCurrent(session)) return false;
      _errorMessage = error.toString();
      return false;
    } finally {
      if (_isCurrent(session)) {
        _isSaving = false;
        update();
      }
    }
  }

  bool _isCurrent(int session) =>
      _sessionGeneration() == session && SessionRepository.isCurrent(session);
}
