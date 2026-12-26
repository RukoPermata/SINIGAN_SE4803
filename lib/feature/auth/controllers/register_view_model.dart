import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import 'auth_session.dart';

/// ViewModel for student registration: validation, pending state, the
/// confirmed role returned by the server and an explicit retry.
///
/// State is reactive ([Rx]) so views observe it with `Obx`; the controller is
/// resolved from the GetX container rather than injected through the widget.
class RegisterViewModel extends GetxController with ReactiveRevision {
  RegisterViewModel(this._session);

  final AuthSession _session;

  final RxBool _isSubmitting = false.obs;
  final RxnString _errorMessage = RxnString();
  final RxnString _confirmedRole = RxnString();
  final RxBool obscurePassword = true.obs;

  final TextEditingController nameController = TextEditingController();
  final TextEditingController identityController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  ({String name, String identityNumber, String email, String password})?
  _lastInput;

  bool get isSubmitting => _isSubmitting.value;
  String? get errorMessage => _errorMessage.value;
  String? get confirmedRole => _confirmedRole.value;

  /// Returns a validation message, or null when the input is acceptable.
  String? validate({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
  }) {
    if (name.trim().isEmpty) return 'Nama lengkap wajib diisi';
    if (identityNumber.trim().isEmpty) return 'NIM/NIP wajib diisi';
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) return 'Email kampus wajib diisi';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(trimmedEmail)) {
      return 'Format email belum valid';
    }
    if (password.isEmpty) return 'Kata sandi wajib diisi';
    if (password.length < 8) return 'Kata sandi minimal 8 karakter';
    return null;
  }

  void toggleObscurePassword() =>
      obscurePassword.value = !obscurePassword.value;

  /// Submits the current form input. Returns the confirmed role on success,
  /// null on validation/network error.
  Future<String?> submitCurrent() => submit(
    name: nameController.text,
    identityNumber: identityController.text,
    email: emailController.text,
    password: passwordController.text,
  );

  /// Returns the confirmed role on success, null on validation/network error.
  Future<String?> submit({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
  }) async {
    if (_isSubmitting.value) return null;
    final message = validate(
      name: name,
      identityNumber: identityNumber,
      email: email,
      password: password,
    );
    if (message != null) {
      _errorMessage.value = message;
      return null;
    }
    final input = (
      name: name.trim(),
      identityNumber: identityNumber.trim(),
      email: email.trim(),
      password: password,
    );
    _lastInput = input;
    _isSubmitting.value = true;
    _errorMessage.value = null;
    try {
      final user = await _session.register(
        name: input.name,
        identityNumber: input.identityNumber,
        email: input.email,
        password: input.password,
        role: 'student',
      );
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
    final input = _lastInput;
    if (input == null) return Future.value(null);
    return submit(
      name: input.name,
      identityNumber: input.identityNumber,
      email: input.email,
      password: input.password,
    );
  }

  @override
  void onClose() {
    nameController.dispose();
    identityController.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.onClose();
  }
}
