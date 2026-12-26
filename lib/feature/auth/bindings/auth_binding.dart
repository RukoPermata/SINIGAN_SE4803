import '../../profile/data/models/user_profile.dart';
import '../../../data/repositories/session_repository.dart';
import '../controllers/auth_session.dart';
import '../controllers/login_view_model.dart';
import '../controllers/register_view_model.dart';

/// Production adapter: [SessionRepository] owns the session.
class _RepositoryAuthSession implements AuthSession {
  @override
  Future<UserProfile> login(String identity, String password) =>
      SessionRepository.instance.login(identity, password);

  @override
  Future<UserProfile> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) => SessionRepository.instance.register(
    name: name,
    identityNumber: identityNumber,
    email: email,
    password: password,
    role: role,
  );
}

/// Composes the auth ViewModels for one screen instance.
///
/// A route-local ViewModel is never registered in the global GetX container:
/// GetX keys instances by type and deletes that key when *any* route that
/// touched it is disposed, so a second route opened while the first is still
/// animating out either shares the old model or loses its own one. Each screen
/// therefore receives its own instance through the constructor and disposes it
/// with its own [State].
class AuthBinding {
  const AuthBinding._();

  /// Model for one login screen instance.
  static LoginViewModel loginViewModel({AuthSession? session}) =>
      LoginViewModel(session ?? _RepositoryAuthSession());

  /// Model for one register screen instance.
  static RegisterViewModel registerViewModel({AuthSession? session}) =>
      RegisterViewModel(session ?? _RepositoryAuthSession());
}
