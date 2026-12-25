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

/// Constructor-injected factories for the auth ViewModels. Screens accept the
/// controller directly so tests can pass a fake [AuthSession].
class AuthBinding {
  const AuthBinding._();

  static LoginViewModel loginController({AuthSession? session}) =>
      LoginViewModel(session ?? _RepositoryAuthSession());

  static RegisterViewModel registerController({AuthSession? session}) =>
      RegisterViewModel(session ?? _RepositoryAuthSession());
}
