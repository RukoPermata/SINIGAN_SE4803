import 'package:get/get.dart';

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

/// Registers the auth ViewModels in the GetX container.
///
/// The screens resolve their controller with `Get.find<T>()`; GetX disposes a
/// route-scoped controller when its route is popped.
class AuthBinding extends Bindings {
  AuthBinding.login({this.session}) : _kind = _AuthKind.login;

  AuthBinding.register({this.session}) : _kind = _AuthKind.register;

  /// Route binding for the login screen.
  static Bindings loginBinding() => AuthBinding.login();

  /// Route binding for the register screen.
  static Bindings registerBinding() => AuthBinding.register();

  final _AuthKind _kind;
  final AuthSession? session;

  @override
  void dependencies() {
    final resolved = session ?? _RepositoryAuthSession();
    switch (_kind) {
      case _AuthKind.login:
        Get.lazyPut<LoginViewModel>(() => LoginViewModel(resolved));
      case _AuthKind.register:
        Get.lazyPut<RegisterViewModel>(() => RegisterViewModel(resolved));
    }
  }
}

enum _AuthKind { login, register }
