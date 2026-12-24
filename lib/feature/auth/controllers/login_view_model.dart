import 'package:get/get.dart';

import 'auth_session.dart';

/// ViewModel for the login form: validation, pending state, the confirmed
/// role returned by the server and an explicit retry of the last attempt.
class LoginViewModel extends GetxController {
  LoginViewModel(this._session);

  final AuthSession _session;

  bool _isSubmitting = false;
  String? _errorMessage;
  String? _confirmedRole;
  String? _lastIdentity;
  String? _lastPassword;

  bool get isSubmitting => _isSubmitting;
  String? get errorMessage => _errorMessage;
  String? get confirmedRole => _confirmedRole;

  /// Returns a validation message, or null when the input is acceptable.
  String? validate(String identity, String password) {
    if (identity.trim().isEmpty) return 'Email atau NIM/NIP wajib diisi';
    if (password.isEmpty) return 'Kata sandi wajib diisi';
    return null;
  }

  /// Returns the confirmed role on success, null on validation/network error.
  Future<String?> submit(String identity, String password) async {
    if (_isSubmitting) return null;
    final message = validate(identity, password);
    if (message != null) {
      _errorMessage = message;
      update();
      return null;
    }
    _lastIdentity = identity.trim();
    _lastPassword = password;
    _isSubmitting = true;
    _errorMessage = null;
    update();
    try {
      final user = await _session.login(_lastIdentity!, _lastPassword!);
      _confirmedRole = user.isAdmin ? 'admin' : 'student';
      return _confirmedRole;
    } catch (error) {
      _errorMessage = error.toString();
      return null;
    } finally {
      _isSubmitting = false;
      update();
    }
  }

  /// Repeats the last valid attempt, keeping the same input.
  Future<String?> retry() {
    if (_lastIdentity == null) return Future.value(null);
    return submit(_lastIdentity!, _lastPassword!);
  }
}
