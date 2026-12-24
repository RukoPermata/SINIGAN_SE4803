import 'package:get/get.dart';

import 'auth_session.dart';

/// ViewModel for student registration: validation, pending state, the
/// confirmed role returned by the server and an explicit retry.
class RegisterViewModel extends GetxController {
  RegisterViewModel(this._session);

  final AuthSession _session;

  static const List<String> roles = ['student', 'admin'];

  bool _isSubmitting = false;
  String? _errorMessage;
  String? _confirmedRole;
  ({
    String name,
    String identityNumber,
    String email,
    String password,
    String role,
  })?
  _lastInput;

  bool get isSubmitting => _isSubmitting;
  String? get errorMessage => _errorMessage;
  String? get confirmedRole => _confirmedRole;

  /// Returns a validation message, or null when the input is acceptable.
  String? validate({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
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
    if (!roles.contains(role)) return 'Peran tidak valid';
    return null;
  }

  /// Returns the confirmed role on success, null on validation/network error.
  Future<String?> submit({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) async {
    if (_isSubmitting) return null;
    final message = validate(
      name: name,
      identityNumber: identityNumber,
      email: email,
      password: password,
      role: role,
    );
    if (message != null) {
      _errorMessage = message;
      update();
      return null;
    }
    final input = (
      name: name.trim(),
      identityNumber: identityNumber.trim(),
      email: email.trim(),
      password: password,
      role: role,
    );
    _lastInput = input;
    _isSubmitting = true;
    _errorMessage = null;
    update();
    try {
      final user = await _session.register(
        name: input.name,
        identityNumber: input.identityNumber,
        email: input.email,
        password: input.password,
        role: input.role,
      );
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
    final input = _lastInput;
    if (input == null) return Future.value(null);
    return submit(
      name: input.name,
      identityNumber: input.identityNumber,
      email: input.email,
      password: input.password,
      role: input.role,
    );
  }
}
