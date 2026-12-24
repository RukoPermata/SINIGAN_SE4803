import '../../../../config/network/api_client.dart';
import '../../../../config/network/api_transport.dart';
import '../../shared/data/models/user_profile.dart';

/// Auth operations injected into the stores. [ApiClientAuthApi] is the
/// production implementation; widget tests bind a fake so no network is
/// touched.
abstract class AuthApi {
  Future<Map<String, dynamic>> login(String identity, String password);
  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  });
  Future<void> logout(String? refreshToken, {String? accessToken});
  Future<UserProfile> getMe();
  Future<UserProfile> updatePreferences(bool notificationsEnabled);
}

/// Endpoint service for authentication and the signed-in profile.
class AuthService implements AuthApi {
  AuthService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
  Future<Map<String, dynamic>> login(String identity, String password) {
    return transport.publicRequest<Map<String, dynamic>>(
      'post',
      '/auth/login',
      body: {'identity': identity, 'password': password},
      parse: (b) => b as Map<String, dynamic>,
    );
  }

  @override
  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) {
    return transport.publicRequest<Map<String, dynamic>>(
      'post',
      '/auth/register',
      body: {
        'name': name,
        'identityNumber': identityNumber,
        'email': email,
        'password': password,
        'role': role,
      },
      parse: (b) => b as Map<String, dynamic>,
    );
  }

  @override
  Future<void> logout(String? refreshToken, {String? accessToken}) =>
      transport.logout(refreshToken, accessToken: accessToken);

  @override
  Future<UserProfile> getMe() {
    return withRefresh(
      () => transport.request<UserProfile>(
        'get',
        '/auth/me',
        parse: (b) => UserProfile.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  @override
  Future<UserProfile> updatePreferences(bool notificationsEnabled) {
    return withRefresh(
      () => transport.request<UserProfile>(
        'patch',
        '/auth/me/preferences',
        body: {'notificationsEnabled': notificationsEnabled},
        parse: (b) => UserProfile.fromJson(b as Map<String, dynamic>),
      ),
    );
  }
}

/// Production adapter: everything delegates to the singleton client.
class ApiClientAuthApi implements AuthApi, RemoteApi {
  const ApiClientAuthApi();

  AuthService get _service => AuthService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  Future<Map<String, dynamic>> login(String identity, String password) =>
      _service.login(identity, password);

  @override
  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) => _service.register(
    name: name,
    identityNumber: identityNumber,
    email: email,
    password: password,
    role: role,
  );

  @override
  Future<void> logout(String? refreshToken, {String? accessToken}) =>
      _service.logout(refreshToken, accessToken: accessToken);

  @override
  Future<UserProfile> getMe() => _service.getMe();

  @override
  Future<UserProfile> updatePreferences(bool notificationsEnabled) =>
      _service.updatePreferences(notificationsEnabled);
}
