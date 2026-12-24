import 'package:get/get.dart';

import '../../core/constants/api_constants.dart';
import 'api_transport.dart';

export 'api_transport.dart'
    show ApiErrorKind, ApiException, RemoteApi, SessionContext;

/// Thrown when a request finishes after the signed-in session was replaced or
/// cleared, so its caller must not apply the result or announce success.
class SessionSuperseded implements Exception {
  const SessionSuperseded();

  @override
  String toString() => 'Session changed';
}

class ApiClient extends GetConnect {
  ApiClient._internal() {
    httpClient.baseUrl = ApiConstants.baseUrl;
    httpClient.timeout = const Duration(seconds: 15);
    _transport = ApiTransport(
      connect: this,
      session: () =>
          SessionContext(sessionId: 'api-client', accessToken: _accessToken),
    );
  }

  /// Test entry point: same refresh policy, injected HTTP boundary.
  ApiClient.withConnect(GetConnect connect) {
    _transport = ApiTransport(
      connect: connect,
      session: () =>
          SessionContext(sessionId: 'api-client', accessToken: _accessToken),
    );
  }

  late ApiTransport _transport;

  /// Test hook: routes the shared client through an injected HTTP boundary.
  void bindTestConnect(GetConnect connect) {
    _transport = ApiTransport(
      connect: connect,
      session: () =>
          SessionContext(sessionId: 'api-client', accessToken: _accessToken),
    );
  }

  static final ApiClient instance = ApiClient._internal();

  int get sessionGeneration => _sessionGeneration;

  String? _accessToken;
  String? _refreshToken;
  int _sessionGeneration = 0;
  Future<bool>? _refreshInFlight;
  int? _refreshSession;
  Future<void> Function(String accessToken, String refreshToken)?
  onTokensRefreshed;

  void setTokens({String? accessToken, String? refreshToken}) {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _sessionGeneration++;
  }

  void clearTokens() {
    _accessToken = null;
    _refreshToken = null;
    _sessionGeneration++;
  }

  String extractErrorMessage(Response<dynamic> res) =>
      ApiTransport.payloadMessage(res);

  Future<T> _withRefresh<T>(Future<T> Function() call) async {
    final failedToken = _accessToken;
    final session = _sessionGeneration;
    try {
      final result = await call();
      if (_sessionGeneration != session) throw const SessionSuperseded();
      return result;
    } on SessionSuperseded {
      rethrow;
    } on ApiException catch (error) {
      if (error.kind != ApiErrorKind.authentication ||
          _refreshToken == null ||
          _refreshToken!.isEmpty) {
        rethrow;
      }
      final refreshed = await _refreshFor(failedToken, session);
      if (!refreshed || _sessionGeneration != session) rethrow;
      // Single replay: a second 401 propagates instead of rotating again.
      final result = await call();
      if (_sessionGeneration != session) throw const SessionSuperseded();
      return result;
    }
  }

  /// One rotation per failed token and session; late 401s reuse its result.
  Future<bool> _refreshFor(String? failedToken, int session) async {
    if (_sessionGeneration != session) return false;
    if (_accessToken != failedToken) {
      return _accessToken != null && _accessToken!.isNotEmpty;
    }

    final pending = _refreshInFlight;
    if (pending != null && _refreshSession == session) return pending;

    final future = _tryRefresh(session);
    _refreshInFlight = future;
    _refreshSession = session;
    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
        _refreshSession = null;
      }
    }
  }

  Future<bool> _tryRefresh(int session) async {
    final refreshToken = _refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) return false;
    try {
      final body = await _transport.publicRequest<Map<String, dynamic>>(
        'post',
        '/auth/refresh',
        body: {'refreshToken': refreshToken},
        parse: (b) => b as Map<String, dynamic>,
      );
      if (_sessionGeneration != session) return false;
      final newAccess = body['accessToken'] as String?;
      final newRefresh = body['refreshToken'] as String?;
      if (newAccess == null ||
          newAccess.isEmpty ||
          newRefresh == null ||
          newRefresh.isEmpty) {
        return false;
      }
      _accessToken = newAccess;
      _refreshToken = newRefresh;
      if (onTokensRefreshed != null) {
        // Persist before any replay so a crash cannot keep the old credential.
        await onTokensRefreshed!(newAccess, newRefresh);
      }
      if (_sessionGeneration != session) return false;
      return true;
    } catch (_) {
      // Outage keeps the credential usable; revocation simply fails the call.
      return false;
    }
  }

  /// Current HTTP boundary; endpoint services read it per call so a connect
  /// swapped after registration still routes through the new one.
  ApiTransport get transport => _transport;

  /// Shared single-rotation refresh runner for endpoint services.
  RefreshRunner get withRefresh => _withRefresh;
}
