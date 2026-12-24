import '../../../data/auth_store.dart';
import '../../../models/user_profile.dart';
import '../view_models/auth_session.dart';
import '../view_models/login_view_model.dart';
import '../view_models/register_view_model.dart';

/// Production adapter: the existing [AuthStore] owns the session for now.
class _StoreAuthSession implements AuthSession {
  @override
  Future<UserProfile> login(String identity, String password) =>
      AuthStore.instance.login(identity, password);

  @override
  Future<UserProfile> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) => AuthStore.instance.register(
    name: name,
    identityNumber: identityNumber,
    email: email,
    password: password,
    role: role,
  );
}

/// Constructor-injected factories for the auth ViewModels. Screens switch to
/// these in task 07; until then callers can inject a fake [AuthSession].
class AuthBinding {
  const AuthBinding._();

  static LoginViewModel loginController({AuthSession? session}) =>
      LoginViewModel(session ?? _StoreAuthSession());

  static RegisterViewModel registerController({AuthSession? session}) =>
      RegisterViewModel(session ?? _StoreAuthSession());
}
