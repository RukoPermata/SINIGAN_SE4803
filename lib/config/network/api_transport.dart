import 'dart:async';

import 'package:get/get.dart';

/// Failure categories endpoint services can branch on without reading text.
enum ApiErrorKind {
  validation,
  authentication,
  forbidden,
  notFound,
  conflict,
  throttled,
  server,
  timeout,
  offline,
  malformedResponse,
  unknown,
}

/// Marker for adapters backed by the network; fakes run offline.
abstract class RemoteApi {}

typedef RefreshRunner = Future<R> Function<R>(Future<R> Function() call);

class ApiException implements Exception {
  ApiException(
    this.message, {
    this.statusCode,
    this.kind = ApiErrorKind.unknown,
  });

  final String message;
  final int? statusCode;
  final ApiErrorKind kind;

  @override
  String toString() => message;
}

/// The session a transport call belongs to and the credential it may attach.
class SessionContext {
  const SessionContext({required this.sessionId, this.accessToken});

  final String sessionId;
  final String? accessToken;
}

/// Narrow, injectable HTTP boundary shared by endpoint services.
///
/// Authenticated calls take their bearer credential from the captured
/// [SessionContext]; public calls (login, register, refresh) never attach one,
/// and logout is a separate operation with no refresh or replay.
class ApiTransport {
  ApiTransport({
    GetConnect? connect,
    required this.session,
    this.timeout = const Duration(seconds: 15),
  }) : _connect = connect ?? GetConnect();

  final GetConnect _connect;
  final SessionContext Function() session;
  final Duration timeout;

  /// Authenticated request. [parse] receives the decoded success body.
  ///
  /// [headers] carries extra request headers, such as the `Idempotency-Key` of
  /// a booking submission. The bearer credential always comes from the
  /// captured session, so a caller can never override it.
  Future<T> request<T>(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
    required T Function(dynamic body) parse,
  }) {
    final token = session().accessToken;
    return _send(
      method: method,
      path: path,
      body: body,
      query: query,
      headers: {
        'Accept': 'application/json',
        ...?headers,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
      parse: parse,
    );
  }

  /// Unauthenticated request for login, register and token rotation.
  Future<T> publicRequest<T>(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    required T Function(dynamic body) parse,
  }) {
    return _send(
      method: method,
      path: path,
      body: body,
      query: query,
      headers: const {'Accept': 'application/json'},
      parse: parse,
    );
  }

  /// Best-effort logout using the captured credential. Never refreshes.
  Future<void> logout(String? refreshToken, {String? accessToken}) async {
    final token = accessToken ?? session().accessToken;
    try {
      await _send(
        method: 'POST',
        path: '/auth/logout',
        body: {'refreshToken': ?refreshToken},
        headers: {
          'Accept': 'application/json',
          if (token != null && token.isNotEmpty)
            'Authorization': 'Bearer $token',
        },
        parse: (_) => null,
      );
    } on ApiException {
      // Best-effort server logout; local session is cleared by the caller.
    }
  }

  Future<T> _send<T>({
    required String method,
    required String path,
    Object? body,
    Map<String, dynamic>? query,
    required Map<String, String> headers,
    required T Function(dynamic body) parse,
  }) async {
    final Response<dynamic> res;
    try {
      res = await _connect
          .request<dynamic>(
            path,
            method,
            body: body,
            query: query,
            headers: headers,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw ApiException('Request timed out', kind: ApiErrorKind.timeout);
    } catch (_) {
      throw ApiException('Network unavailable', kind: ApiErrorKind.offline);
    }

    if (res.statusCode == null) {
      // shortcut: GetConnect folds timeout/socket errors into statusText;
      // switch to typed errors when GetConnect exposes them.
      final text = res.statusText ?? '';
      final timedOut =
          text.contains('TimeoutException') || text.contains('timed out');
      throw ApiException(
        timedOut ? 'Request timed out' : 'Network unavailable',
        kind: timedOut ? ApiErrorKind.timeout : ApiErrorKind.offline,
      );
    }

    if (!res.isOk) {
      throw ApiException(
        payloadMessage(res),
        statusCode: res.statusCode,
        kind: kindFor(res.statusCode),
      );
    }

    try {
      return parse(res.body);
    } catch (_) {
      throw ApiException(
        'Malformed server response',
        statusCode: res.statusCode,
        kind: ApiErrorKind.malformedResponse,
      );
    }
  }

  static ApiErrorKind kindFor(int? status) => switch (status) {
    400 || 422 => ApiErrorKind.validation,
    401 => ApiErrorKind.authentication,
    403 => ApiErrorKind.forbidden,
    404 => ApiErrorKind.notFound,
    409 => ApiErrorKind.conflict,
    429 => ApiErrorKind.throttled,
    final int s when s >= 500 && s <= 599 => ApiErrorKind.server,
    _ => ApiErrorKind.unknown,
  };

  /// Extracts only the public Nest `message` (string or list) or status text.
  /// Other payload fields are never echoed, so private data cannot leak.
  static String payloadMessage(Response<dynamic> res) {
    final body = res.body;
    if (body is Map) {
      final msg = body['message'];
      if (msg is List && msg.isNotEmpty) {
        return msg.map((e) => e.toString()).join(', ');
      }
      if (msg is String && msg.isNotEmpty) {
        return msg;
      }
    }
    final statusText = res.statusText;
    if (statusText != null && statusText.isNotEmpty) {
      return statusText;
    }
    return 'Request failed (${res.statusCode ?? 'network error'})';
  }
}
