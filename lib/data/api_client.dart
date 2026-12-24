import 'package:get/get.dart';

import '../core/constants/api_constants.dart';
import '../models/app_notification.dart';
import '../models/blackout_period.dart';
import '../models/booking.dart';
import '../models/regular_schedule.dart';
import '../models/room.dart';
import '../models/user_profile.dart';
import 'services/transport.dart';

export 'services/transport.dart'
    show ApiErrorKind, ApiException, SessionContext;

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

  // ==========================================
  // AUTH
  // ==========================================

  Future<Map<String, dynamic>> login(String identity, String password) {
    return _transport.publicRequest<Map<String, dynamic>>(
      'post',
      '/auth/login',
      body: {'identity': identity, 'password': password},
      parse: (b) => b as Map<String, dynamic>,
    );
  }

  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) {
    return _transport.publicRequest<Map<String, dynamic>>(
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

  Future<void> logout(String? refreshToken, {String? accessToken}) =>
      _transport.logout(refreshToken, accessToken: accessToken);

  Future<UserProfile> getMe() {
    return _withRefresh(
      () => _transport.request<UserProfile>(
        'get',
        '/auth/me',
        parse: (b) => UserProfile.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<UserProfile> updatePreferences(bool notificationsEnabled) {
    return _withRefresh(
      () => _transport.request<UserProfile>(
        'patch',
        '/auth/me/preferences',
        body: {'notificationsEnabled': notificationsEnabled},
        parse: (b) => UserProfile.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  // ==========================================
  // ROOMS
  // ==========================================

  Future<List<Room>> getRooms() {
    return _withRefresh(
      () => _transport.request<List<Room>>(
        'get',
        '/rooms',
        parse: (b) => (b as List<dynamic>)
            .map((e) => Room.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Future<Room> createRoom(Room room) {
    return _withRefresh(
      () => _transport.request<Room>(
        'post',
        '/rooms',
        body: {
          'name': room.name,
          'building': room.building,
          'floor': room.floor,
          'capacity': room.capacity,
          'facilities': room.facilities,
          'imageUrl': room.imageUrl,
          'isActive': room.isActive,
          'targetLayout': room.targetLayout,
          'description': room.description,
          'locationNotes': room.locationNotes,
          if (room.latitude != null) 'latitude': room.latitude,
          if (room.longitude != null) 'longitude': room.longitude,
        },
        parse: (b) => Room.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<Room> updateRoom(Room room) {
    return _withRefresh(
      () => _transport.request<Room>(
        'patch',
        '/rooms/${room.id}',
        body: {
          'name': room.name,
          'building': room.building,
          'floor': room.floor,
          'capacity': room.capacity,
          'facilities': room.facilities,
          'imageUrl': room.imageUrl,
          'isActive': room.isActive,
          'targetLayout': room.targetLayout,
          'description': room.description,
          'locationNotes': room.locationNotes,
          if (room.latitude != null) 'latitude': room.latitude,
          if (room.longitude != null) 'longitude': room.longitude,
        },
        parse: (b) => Room.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<Room> toggleRoomStatus(String id) {
    return _withRefresh(
      () => _transport.request<Room>(
        'patch',
        '/rooms/$id/toggle-status',
        body: {},
        parse: (b) => Room.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<void> deleteRoom(String id) {
    return _withRefresh(
      () => _transport.request<void>('delete', '/rooms/$id', parse: (_) {}),
    );
  }

  // ==========================================
  // SCHEDULES
  // ==========================================

  Future<List<RegularSchedule>> getSchedules() {
    return _withRefresh(
      () => _transport.request<List<RegularSchedule>>(
        'get',
        '/schedules',
        parse: (b) => (b as List<dynamic>)
            .map((e) => RegularSchedule.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Future<RegularSchedule> createSchedule(RegularSchedule schedule) {
    return _withRefresh(
      () => _transport.request<RegularSchedule>(
        'post',
        '/schedules',
        body: {
          'roomId': schedule.roomId,
          'courseCode': schedule.courseCode,
          'courseName': schedule.courseName,
          'lecturerName': schedule.lecturerName,
          'classGroup': schedule.classGroup,
          'dayOfWeek': schedule.dayOfWeek,
          'startTime': schedule.startTime,
          'endTime': schedule.endTime,
          'semester': schedule.semester,
          'isActive': schedule.isActive,
        },
        parse: (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<RegularSchedule> updateSchedule(RegularSchedule schedule) {
    return _withRefresh(
      () => _transport.request<RegularSchedule>(
        'patch',
        '/schedules/${schedule.id}',
        body: {
          'roomId': schedule.roomId,
          'courseCode': schedule.courseCode,
          'courseName': schedule.courseName,
          'lecturerName': schedule.lecturerName,
          'classGroup': schedule.classGroup,
          'dayOfWeek': schedule.dayOfWeek,
          'startTime': schedule.startTime,
          'endTime': schedule.endTime,
          'semester': schedule.semester,
          'isActive': schedule.isActive,
        },
        parse: (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<RegularSchedule> toggleScheduleStatus(String id) {
    return _withRefresh(
      () => _transport.request<RegularSchedule>(
        'patch',
        '/schedules/$id/toggle-status',
        body: {},
        parse: (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<void> deleteSchedule(String id) {
    return _withRefresh(
      () => _transport.request<void>('delete', '/schedules/$id', parse: (_) {}),
    );
  }

  // ==========================================
  // BLACKOUTS
  // ==========================================

  Future<List<BlackoutPeriod>> getBlackouts() {
    return _withRefresh(
      () => _transport.request<List<BlackoutPeriod>>(
        'get',
        '/blackouts',
        parse: (b) => (b as List<dynamic>)
            .map((e) => BlackoutPeriod.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) {
    return _withRefresh(
      () => _transport.request<BlackoutPeriod>(
        'post',
        '/blackouts',
        body: {
          'roomId': period.roomId,
          'title': period.title,
          'reason': period.reason,
          'startDate': period.startDate.toUtc().toIso8601String(),
          'endDate': period.endDate.toUtc().toIso8601String(),
          'isActive': period.isActive,
          'createdBy': period.createdBy,
        },
        parse: (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period) {
    return _withRefresh(
      () => _transport.request<BlackoutPeriod>(
        'patch',
        '/blackouts/${period.id}',
        body: {
          'roomId': period.roomId,
          'title': period.title,
          'reason': period.reason,
          'startDate': period.startDate.toUtc().toIso8601String(),
          'endDate': period.endDate.toUtc().toIso8601String(),
          'isActive': period.isActive,
          'createdBy': period.createdBy,
        },
        parse: (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<BlackoutPeriod> toggleBlackoutStatus(String id) {
    return _withRefresh(
      () => _transport.request<BlackoutPeriod>(
        'patch',
        '/blackouts/$id/toggle-status',
        body: {},
        parse: (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<void> deleteBlackout(String id) {
    return _withRefresh(
      () => _transport.request<void>('delete', '/blackouts/$id', parse: (_) {}),
    );
  }

  // ==========================================
  // BOOKINGS
  // ==========================================

  Future<List<Booking>> getBookings() {
    return _withRefresh(
      () => _transport.request<List<Booking>>(
        'get',
        '/bookings',
        parse: (b) => (b as List<dynamic>)
            .map((e) => Booking.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) {
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return _withRefresh(
      () => _transport.request<Booking>(
        'post',
        '/bookings',
        body: {
          'roomId': roomId,
          'date': dateStr,
          'startTime': startTime,
          'endTime': endTime,
          'purpose': purpose,
        },
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<Booking> approveBooking(String id) {
    return _withRefresh(
      () => _transport.request<Booking>(
        'patch',
        '/bookings/$id/approve',
        body: {},
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<Booking> rejectBooking(String id, String reason) {
    return _withRefresh(
      () => _transport.request<Booking>(
        'patch',
        '/bookings/$id/reject',
        body: {'rejectionReason': reason},
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  }) {
    return _withRefresh(
      () => _transport.request<Booking>(
        'patch',
        '/bookings/$id/photos',
        body: {
          'beforePhotoUrl': ?beforePhotoUrl,
          'afterPhotoUrl': ?afterPhotoUrl,
        },
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  }) {
    return _withRefresh(
      () => _transport.request<Booking>(
        'patch',
        '/bookings/$id/inspection',
        body: {
          'inspectionStatus': inspectionStatus,
          'inspectionNotes': ?inspectionNotes,
        },
        parse: (b) => Booking.fromJson(b as Map<String, dynamic>),
      ),
    );
  }

  // ==========================================
  // NOTIFICATIONS
  // ==========================================

  Future<({List<AppNotification> items, int unreadCount})> getNotifications() {
    return _withRefresh(
      () =>
          _transport.request<({List<AppNotification> items, int unreadCount})>(
            'get',
            '/notifications',
            parse: (b) {
              final map = b as Map<String, dynamic>;
              final items = (map['items'] as List<dynamic>? ?? [])
                  .map(
                    (e) => AppNotification.fromJson(e as Map<String, dynamic>),
                  )
                  .toList();
              final unreadCount = (map['unreadCount'] as num?)?.toInt() ?? 0;
              return (items: items, unreadCount: unreadCount);
            },
          ),
    );
  }

  Future<void> markNotificationRead(String id) {
    return _withRefresh(
      () => _transport.request<void>(
        'patch',
        '/notifications/$id/read',
        body: {},
        parse: (_) {},
      ),
    );
  }

  Future<void> markAllNotificationsRead() {
    return _withRefresh(
      () => _transport.request<void>(
        'patch',
        '/notifications/read-all',
        body: {},
        parse: (_) {},
      ),
    );
  }

  // ==========================================
  // DASHBOARD
  // ==========================================

  Future<Map<String, dynamic>> getDashboardStats() {
    return _withRefresh(
      () => _transport.request<Map<String, dynamic>>(
        'get',
        '/dashboard/stats',
        parse: (b) => b as Map<String, dynamic>,
      ),
    );
  }
}
