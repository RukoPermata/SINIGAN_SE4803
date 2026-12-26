import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import 'auth_session.dart';

/// ViewModel for the login form: validation, pending state, the confirmed
/// role returned by the server and an explicit retry of the last attempt.
///
/// State is reactive ([Rx]) so the view observes it with `Obx`. The form's
/// own input (the text controllers, the obscured-password flag) lives here
/// too, so the screen is a [StatelessWidget] resolved from the GetX container.
class LoginViewModel extends GetxController with ReactiveRevision {
  LoginViewModel(this._session);

  final AuthSession _session;

  final RxBool _isSubmitting = false.obs;
  final RxnString _errorMessage = RxnString();
  final RxnString _confirmedRole = RxnString();
  final RxBool obscurePassword = true.obs;

  final TextEditingController identityController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  String? _lastIdentity;
  String? _lastPassword;

  bool get isSubmitting => _isSubmitting.value;
  String? get errorMessage => _errorMessage.value;
  String? get confirmedRole => _confirmedRole.value;

  /// Returns a validation message, or null when the input is acceptable.
  String? validate(String identity, String password) {
    if (identity.trim().isEmpty) return 'Email atau NIM/NIP wajib diisi';
    if (password.isEmpty) return 'Kata sandi wajib diisi';
    return null;
  }

  void toggleObscurePassword() =>
      obscurePassword.value = !obscurePassword.value;

  /// Submits the current form input. Returns the confirmed role on success,
  /// null on validation/network error.
  Future<String?> submitCurrent() =>
      submit(identityController.text, passwordController.text);

  /// Returns the confirmed role on success, null on validation/network error.
  Future<String?> submit(String identity, String password) async {
    if (_isSubmitting.value) return null;
    final message = validate(identity, password);
    if (message != null) {
      _errorMessage.value = message;
      return null;
    }
    _lastIdentity = identity.trim();
    _lastPassword = password;
    _isSubmitting.value = true;
    _errorMessage.value = null;
    try {
      final user = await _session.login(_lastIdentity!, _lastPassword!);
      _confirmedRole.value = user.isAdmin ? 'admin' : 'student';
      return _confirmedRole.value;
    } catch (error) {
      _errorMessage.value = error.toString();
      return null;
    } finally {
      _isSubmitting.value = false;
    }
  }

  /// Repeats the last valid attempt, keeping the same input.
  Future<String?> retry() {
    if (_lastIdentity == null) return Future.value(null);
    return submit(_lastIdentity!, _lastPassword!);
  }

  @override
  void onClose() {
    identityController.dispose();
    passwordController.dispose();
    super.onClose();
  }
}
