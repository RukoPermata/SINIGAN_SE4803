import '../../profile/data/models/user_profile.dart';

/// Narrow auth contract injected into the auth ViewModels. The production
/// adapter delegates to `SessionRepository`; tests pass a fake.
abstract interface class AuthSession {
  Future<UserProfile> login(String identity, String password);
  Future<UserProfile> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  });
}
