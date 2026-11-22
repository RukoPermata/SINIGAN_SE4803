import 'package:get/get.dart';

import '../core/constants/api_constants.dart';
import '../models/app_notification.dart';
import '../models/blackout_period.dart';
import '../models/booking.dart';
import '../models/regular_schedule.dart';
import '../models/room.dart';
import '../models/user_profile.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient extends GetConnect {
  ApiClient._internal() {
    httpClient.baseUrl = ApiConstants.baseUrl;
    httpClient.timeout = const Duration(seconds: 15);

    httpClient.addRequestModifier<dynamic>((request) {
      request.headers['Accept'] = 'application/json';
      if (_accessToken != null && _accessToken!.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $_accessToken';
      }
      return request;
    });
  }

  static final ApiClient instance = ApiClient._internal();

  String? _accessToken;
  String? _refreshToken;
  Future<void> Function(String accessToken, String refreshToken)?
      onTokensRefreshed;

  void setTokens({String? accessToken, String? refreshToken}) {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  void clearTokens() {
    _accessToken = null;
    _refreshToken = null;
  }

  String extractErrorMessage(Response<dynamic> res) {
    final body = res.body;
    if (body is Map<String, dynamic>) {
      final msg = body['message'];
      if (msg is List && msg.isNotEmpty) {
        return msg.map((e) => e.toString()).join(', ');
      }
      if (msg is String && msg.isNotEmpty) {
        return msg;
      }
    }
    if (res.statusText != null && res.statusText!.isNotEmpty) {
      return res.statusText!;
    }
    return 'Request failed (${res.statusCode ?? 'network error'})';
  }

  Future<Response<dynamic>> _withRefresh(
    Future<Response<dynamic>> Function() call,
  ) async {
    var res = await call();
    if (res.statusCode == 401 &&
        _refreshToken != null &&
        _refreshToken!.isNotEmpty) {
      final refreshed = await _tryRefresh();
      if (refreshed) {
        res = await call();
      }
    }
    return res;
  }

  Future<bool> _tryRefresh() async {
    try {
      final res = await post('/auth/refresh', {'refreshToken': _refreshToken});
      if (!res.isOk || res.body is! Map<String, dynamic>) return false;
      final body = res.body as Map<String, dynamic>;
      final newAccess = body['accessToken'] as String?;
      final newRefresh = body['refreshToken'] as String?;
      if (newAccess == null || newRefresh == null) return false;
      _accessToken = newAccess;
      _refreshToken = newRefresh;
      if (onTokensRefreshed != null) {
        await onTokensRefreshed!(newAccess, newRefresh);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  T _unwrap<T>(Response<dynamic> res, T Function(dynamic body) parser) {
    if (!res.isOk) {
      throw ApiException(extractErrorMessage(res), statusCode: res.statusCode);
    }
    return parser(res.body);
  }

  // ==========================================
  // AUTH
  // ==========================================

  Future<Map<String, dynamic>> login(String identity, String password) async {
    final res = await post('/auth/login', {
      'identity': identity,
      'password': password,
    });
    return _unwrap(res, (b) => b as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> register({
    required String name,
    required String identityNumber,
    required String email,
    required String password,
    required String role,
  }) async {
    final res = await post('/auth/register', {
      'name': name,
      'identityNumber': identityNumber,
      'email': email,
      'password': password,
      'role': role,
    });
    return _unwrap(res, (b) => b as Map<String, dynamic>);
  }

  Future<void> logout(String? refreshToken) async {
    try {
      await _withRefresh(
        () => post('/auth/logout', {
          if (refreshToken != null) 'refreshToken': refreshToken,
        }),
      );
    } catch (_) {
      // Best-effort server logout
    }
  }

  Future<UserProfile> getMe() async {
    final res = await _withRefresh(() => get('/auth/me'));
    return _unwrap(
      res,
      (b) => UserProfile.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<UserProfile> updatePreferences(bool notificationsEnabled) async {
    final res = await _withRefresh(
      () => patch('/auth/me/preferences', {
        'notificationsEnabled': notificationsEnabled,
      }),
    );
    return _unwrap(
      res,
      (b) => UserProfile.fromJson(b as Map<String, dynamic>),
    );
  }

  // ==========================================
  // ROOMS
  // ==========================================

  Future<List<Room>> getRooms() async {
    final res = await _withRefresh(() => get('/rooms'));
    return _unwrap(
      res,
      (b) => (b as List<dynamic>)
          .map((e) => Room.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<Room> createRoom(Room room) async {
    final res = await _withRefresh(
      () => post('/rooms', {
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
      }),
    );
    return _unwrap(res, (b) => Room.fromJson(b as Map<String, dynamic>));
  }

  Future<Room> updateRoom(Room room) async {
    final res = await _withRefresh(
      () => patch('/rooms/${room.id}', {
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
      }),
    );
    return _unwrap(res, (b) => Room.fromJson(b as Map<String, dynamic>));
  }

  Future<Room> toggleRoomStatus(String id) async {
    final res = await _withRefresh(() => patch('/rooms/$id/toggle-status', {}));
    return _unwrap(res, (b) => Room.fromJson(b as Map<String, dynamic>));
  }

  Future<void> deleteRoom(String id) async {
    final res = await _withRefresh(() => delete('/rooms/$id'));
    _unwrap(res, (_) => null);
  }

  // ==========================================
  // SCHEDULES
  // ==========================================

  Future<List<RegularSchedule>> getSchedules() async {
    final res = await _withRefresh(() => get('/schedules'));
    return _unwrap(
      res,
      (b) => (b as List<dynamic>)
          .map((e) => RegularSchedule.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<RegularSchedule> createSchedule(RegularSchedule schedule) async {
    final res = await _withRefresh(
      () => post('/schedules', {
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
      }),
    );
    return _unwrap(
      res,
      (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<RegularSchedule> updateSchedule(RegularSchedule schedule) async {
    final res = await _withRefresh(
      () => patch('/schedules/${schedule.id}', {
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
      }),
    );
    return _unwrap(
      res,
      (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<RegularSchedule> toggleScheduleStatus(String id) async {
    final res = await _withRefresh(
      () => patch('/schedules/$id/toggle-status', {}),
    );
    return _unwrap(
      res,
      (b) => RegularSchedule.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<void> deleteSchedule(String id) async {
    final res = await _withRefresh(() => delete('/schedules/$id'));
    _unwrap(res, (_) => null);
  }

  // ==========================================
  // BLACKOUTS
  // ==========================================

  Future<List<BlackoutPeriod>> getBlackouts() async {
    final res = await _withRefresh(() => get('/blackouts'));
    return _unwrap(
      res,
      (b) => (b as List<dynamic>)
          .map((e) => BlackoutPeriod.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<BlackoutPeriod> createBlackout(BlackoutPeriod period) async {
    final res = await _withRefresh(
      () => post('/blackouts', {
        'roomId': period.roomId,
        'title': period.title,
        'reason': period.reason,
        'startDate': period.startDate.toUtc().toIso8601String(),
        'endDate': period.endDate.toUtc().toIso8601String(),
        'isActive': period.isActive,
        'createdBy': period.createdBy,
      }),
    );
    return _unwrap(
      res,
      (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<BlackoutPeriod> updateBlackout(BlackoutPeriod period) async {
    final res = await _withRefresh(
      () => patch('/blackouts/${period.id}', {
        'roomId': period.roomId,
        'title': period.title,
        'reason': period.reason,
        'startDate': period.startDate.toUtc().toIso8601String(),
        'endDate': period.endDate.toUtc().toIso8601String(),
        'isActive': period.isActive,
        'createdBy': period.createdBy,
      }),
    );
    return _unwrap(
      res,
      (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<BlackoutPeriod> toggleBlackoutStatus(String id) async {
    final res = await _withRefresh(
      () => patch('/blackouts/$id/toggle-status', {}),
    );
    return _unwrap(
      res,
      (b) => BlackoutPeriod.fromJson(b as Map<String, dynamic>),
    );
  }

  Future<void> deleteBlackout(String id) async {
    final res = await _withRefresh(() => delete('/blackouts/$id'));
    _unwrap(res, (_) => null);
  }

  // ==========================================
  // BOOKINGS
  // ==========================================

  Future<List<Booking>> getBookings() async {
    final res = await _withRefresh(() => get('/bookings'));
    return _unwrap(
      res,
      (b) => (b as List<dynamic>)
          .map((e) => Booking.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<Booking> createBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) async {
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final res = await _withRefresh(
      () => post('/bookings', {
        'roomId': roomId,
        'date': dateStr,
        'startTime': startTime,
        'endTime': endTime,
        'purpose': purpose,
      }),
    );
    return _unwrap(res, (b) => Booking.fromJson(b as Map<String, dynamic>));
  }

  Future<Booking> approveBooking(String id) async {
    final res = await _withRefresh(() => patch('/bookings/$id/approve', {}));
    return _unwrap(res, (b) => Booking.fromJson(b as Map<String, dynamic>));
  }

  Future<Booking> rejectBooking(String id, String reason) async {
    final res = await _withRefresh(
      () => patch('/bookings/$id/reject', {'rejectionReason': reason}),
    );
    return _unwrap(res, (b) => Booking.fromJson(b as Map<String, dynamic>));
  }

  Future<Booking> updateBookingPhotos(
    String id, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
  }) async {
    final res = await _withRefresh(
      () => patch('/bookings/$id/photos', {
        if (beforePhotoUrl != null) 'beforePhotoUrl': beforePhotoUrl,
        if (afterPhotoUrl != null) 'afterPhotoUrl': afterPhotoUrl,
      }),
    );
    return _unwrap(res, (b) => Booking.fromJson(b as Map<String, dynamic>));
  }

  Future<Booking> inspectBooking(
    String id, {
    required String inspectionStatus,
    String? inspectionNotes,
  }) async {
    final res = await _withRefresh(
      () => patch('/bookings/$id/inspection', {
        'inspectionStatus': inspectionStatus,
        if (inspectionNotes != null) 'inspectionNotes': inspectionNotes,
      }),
    );
    return _unwrap(res, (b) => Booking.fromJson(b as Map<String, dynamic>));
  }

  // ==========================================
  // NOTIFICATIONS
  // ==========================================

  Future<({List<AppNotification> items, int unreadCount})>
      getNotifications() async {
    final res = await _withRefresh(() => get('/notifications'));
    return _unwrap(res, (b) {
      final map = b as Map<String, dynamic>;
      final items = (map['items'] as List<dynamic>? ?? [])
          .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
          .toList();
      final unreadCount = (map['unreadCount'] as num?)?.toInt() ?? 0;
      return (items: items, unreadCount: unreadCount);
    });
  }

  Future<void> markNotificationRead(String id) async {
    final res = await _withRefresh(() => patch('/notifications/$id/read', {}));
    _unwrap(res, (_) => null);
  }

  Future<void> markAllNotificationsRead() async {
    final res = await _withRefresh(() => patch('/notifications/read-all', {}));
    _unwrap(res, (_) => null);
  }

  // ==========================================
  // DASHBOARD
  // ==========================================

  Future<Map<String, dynamic>> getDashboardStats() async {
    final res = await _withRefresh(() => get('/dashboard/stats'));
    return _unwrap(res, (b) => b as Map<String, dynamic>);
  }
}
