import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/network/api_transport.dart';
import '../core/helper/date_time_utils.dart';
import 'api_ports.dart';
import '../feature/notifications/data/models/app_notification.dart';
import '../feature/rooms/controllers/room_catalog_controller.dart';
import '../feature/schedules/data/models/blackout_period.dart';
import '../feature/bookings/data/models/booking.dart';
import '../feature/schedules/data/models/regular_schedule.dart';
import '../feature/rooms/data/models/room.dart';
import 'repositories/room_repository.dart';
import 'repositories/session_repository.dart';
import 'services/blackout_service.dart';
import 'services/booking_service.dart';
import 'services/notification_service.dart';
import 'services/room_service.dart';
import 'services/schedule_service.dart';

/// Single source of truth aplikasi SINI-GAN.
/// Menyimpan seluruh data (ruangan, peminjaman, jadwal kuliah, dan blackout) di memori
/// dan mem-persistensinya secara lokal melalui [SharedPreferences] dalam format JSON.
/// Menggunakan [GetxController] agar perubahan data langsung reaktif tercermin pada
/// seluruh layar aplikasi yang mendengarkan instance ini.
class MockDataStore extends GetxController implements RoomCatalogRepository {
  MockDataStore._internal() {
    registerProductionServices();
    _roomRepository.onRoomsChanged = _save;
    // One session event drives startup, login and registration sync.
    SessionRepository.instance.onAuthenticated = ({required bool restored}) {
      unawaited(syncFromServer());
    };
    _bookings = [];
    _regularSchedules = [];
    _blackoutPeriods = [];
  }

  RoomRepository get _roomRepository => RoomRepository.instance;

  static MockDataStore? _instance;

  /// Sumber operasi backend; tes mengganti binding ini dengan fake.
  RoomApi get _roomApi => Get.find<RoomApi>();
  ScheduleApi get _scheduleApi => Get.find<ScheduleApi>();
  BlackoutApi get _blackoutApi => Get.find<BlackoutApi>();
  BookingApi get _bookingApi => Get.find<BookingApi>();
  NotificationApi get _notificationApi => Get.find<NotificationApi>();

  /// True pada implementasi produksi (berbasis jaringan), false pada fake tes.
  bool get _remote => _roomApi is RemoteApi;

  /// Mengganti operasi backend (dipakai tes sebelum store disentuh).
  /// Mengosongkan seluruh data di memori tanpa menyentuh SharedPreferences.
  void clearForTest() {
    _roomRepository.reset();
    _bookings = [];
    _regularSchedules = [];
    _blackoutPeriods = [];
    _notifications = [];
    _unreadNotificationCount = 0;
    _failedReads.clear();
    _roomsConfirmed = false;
    _syncing = false;
    update();
  }

  static void bindDataApi(DataApi api) => registerDataApi(api);

  /// Singleton instance agar seluruh layar mengakses data yang sama.
  /// Terdaftar otomatis pada container dependensi GetX melalui `Get.put`.
  static MockDataStore get instance {
    if (Get.isRegistered<MockDataStore>()) {
      return Get.find<MockDataStore>();
    }
    final controller = _instance ??= MockDataStore._internal();
    Get.put<MockDataStore>(controller, permanent: true);
    return controller;
  }

  // Kunci penyimpanan lokal
  static const String _kRooms = 'sg_rooms';
  static const String _kBookings = 'sg_bookings';
  static const String _kSchedules = 'sg_schedules';
  static const String _kBlackouts = 'sg_blackouts';

  late List<Booking> _bookings;
  late List<RegularSchedule> _regularSchedules;
  late List<BlackoutPeriod> _blackoutPeriods;
  List<AppNotification> _notifications = [];
  int _unreadNotificationCount = 0;
  bool _roomsConfirmed = false;

  // ==========================================
  // PERSISTENCE
  // ==========================================

  /// Memuat data cache dari penyimpanan lokal.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    _roomRepository.setAll(
      _decodeList(prefs.getString(_kRooms), Room.fromJson) ?? [],
    );
    _bookings =
        _decodeList(prefs.getString(_kBookings), Booking.fromJson) ?? [];
    _regularSchedules =
        _decodeList(prefs.getString(_kSchedules), RegularSchedule.fromJson) ??
        [];
    _blackoutPeriods =
        _decodeList(prefs.getString(_kBlackouts), BlackoutPeriod.fromJson) ??
        [];

    update();
  }

  /// Menghapus seluruh data cache lokal (dipanggil saat logout).
  Future<void> clear() async {
    _roomRepository.reset();
    _bookings = [];
    _regularSchedules = [];
    _blackoutPeriods = [];
    _notifications = [];
    _unreadNotificationCount = 0;
    _failedReads.clear();
    _roomsConfirmed = false;
    _syncing = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRooms);
      await prefs.remove(_kBookings);
      await prefs.remove(_kSchedules);
      await prefs.remove(_kBlackouts);
    } catch (_) {}
    update();
  }

  List<T>? _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((e) => fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return null;
    }
  }

  /// Menulis seluruh koleksi ke penyimpanan lokal. Kegagalan penyimpanan
  /// (misalnya saat unit test tanpa plugin) diabaikan agar aplikasi tidak crash.
  Future<void> _persist({int? session}) async {
    final origin = session ?? SessionRepository.generation;
    final rooms = jsonEncode(
      _roomRepository.rooms.map((r) => r.toJson()).toList(),
    );
    final bookings = jsonEncode(_bookings.map((b) => b.toJson()).toList());
    final schedules = jsonEncode(
      _regularSchedules.map((s) => s.toJson()).toList(),
    );
    final blackouts = jsonEncode(
      _blackoutPeriods.map((bo) => bo.toJson()).toList(),
    );
    try {
      final p = await SharedPreferences.getInstance();
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kRooms, rooms);
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kBookings, bookings);
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kSchedules, schedules);
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kBlackouts, blackouts);
    } catch (_) {
      // Penyimpanan lokal tidak tersedia - lewati.
    }
  }

  void _save() {
    _persist(session: SessionRepository.generation);
  }

  // ==========================================
  // GETTERS
  // ==========================================

  /// Daftar seluruh ruangan kampus (dimiliki oleh [RoomRepository]).
  @override
  List<Room> get rooms => _roomRepository.rooms;

  /// Daftar seluruh permohonan peminjaman
  List<Booking> get bookings => List.unmodifiable(_bookings);

  /// Daftar seluruh jadwal perkuliahan reguler mingguan
  List<RegularSchedule> get regularSchedules =>
      List.unmodifiable(_regularSchedules);

  /// Daftar seluruh periode blackout/pemblokiran ruangan
  List<BlackoutPeriod> get blackoutPeriods =>
      List.unmodifiable(_blackoutPeriods);

  /// Daftar notifikasi pengguna
  List<AppNotification> get notifications => List.unmodifiable(_notifications);

  /// Jumlah notifikasi yang belum dibaca
  int get unreadNotificationCount => _unreadNotificationCount;

  /// Resource keys whose last read failed; a retry reloads only these.
  final Set<String> _failedReads = {};

  static const _readRooms = 'rooms';
  static const _readSchedules = 'schedules';
  static const _readBlackouts = 'blackouts';
  static const _readBookings = 'bookings';
  static const _readNotifications = 'notifications';
  static const _allReads = [
    _readRooms,
    _readSchedules,
    _readBlackouts,
    _readBookings,
    _readNotifications,
  ];

  bool get hasFailedReads => _failedReads.isNotEmpty;

  /// True once a server read confirmed the room list (a disk cache alone is
  /// unconfirmed and shown as stale until a read succeeds).
  @override
  bool get roomsConfirmed => _roomsConfirmed;

  @override
  bool get roomsFailed => _failedReads.contains(_readRooms);

  @override
  bool get isSyncing => _syncing;

  bool _syncing = false;

  @override
  VoidCallback listen(VoidCallback listener) {
    addListener(listener);
    return () => removeListener(listener);
  }

  @override
  Future<void> retry() {
    if (_failedReads.isNotEmpty) return retryFailedReads();
    return syncFromServer();
  }

  /// Sinkronisasi seluruh data dari backend API jika sudah login ke server.
  ///
  /// Each resource loads independently, so one failed endpoint (for example
  /// notifications) never blocks the catalog or history. Failures are kept in
  /// [_failedReads] and [retryFailedReads] reloads only those.
  Future<void> syncFromServer() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return;
    final session = SessionRepository.generation;
    _failedReads.clear();
    await _loadReads(_allReads, session);
  }

  /// Retries only the reads that failed in the last sync.
  Future<void> retryFailedReads() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return;
    if (_failedReads.isEmpty) return;
    final session = SessionRepository.generation;
    final targets = List<String>.of(_failedReads);
    await _loadReads(targets, session);
  }

  Future<void> _loadReads(List<String> targets, int session) async {
    final roomRevision = _roomRepository.revision;
    _syncing = true;
    update();
    Future<T?> read<T>(String key, Future<T> Function() call) async {
      try {
        final value = await call();
        _failedReads.remove(key);
        return value;
      } catch (_) {
        _failedReads.add(key);
        return null;
      }
    }

    final results = await Future.wait<Object?>([
      if (targets.contains(_readRooms)) read(_readRooms, _roomApi.getRooms),
      if (targets.contains(_readSchedules))
        read(_readSchedules, _scheduleApi.getSchedules),
      if (targets.contains(_readBlackouts))
        read(_readBlackouts, _blackoutApi.getBlackouts),
      if (targets.contains(_readBookings))
        read(_readBookings, _bookingApi.getBookings),
      if (targets.contains(_readNotifications))
        read(_readNotifications, _notificationApi.getNotifications),
    ]);
    if (!SessionRepository.isCurrent(session)) return;
    var i = 0;
    final roomsResult = targets.contains(_readRooms)
        ? results[i++] as List<Room>?
        : null;
    final schedules = targets.contains(_readSchedules)
        ? results[i++] as List<RegularSchedule>?
        : null;
    final blackouts = targets.contains(_readBlackouts)
        ? results[i++] as List<BlackoutPeriod>?
        : null;
    final bookings = targets.contains(_readBookings)
        ? results[i++] as List<Booking>?
        : null;
    final notifRes = targets.contains(_readNotifications)
        ? results[i++] as ({List<AppNotification> items, int unreadCount})?
        : null;

    final staleList = _roomRepository.revision != roomRevision;
    if (roomsResult != null) {
      _roomRepository.replaceFromServer(roomsResult, since: roomRevision);
      _roomsConfirmed = true;
    }
    if (schedules != null) {
      if (staleList) {
        // A confirmed room change landed while this list was in flight: drop
        // rows for rooms that are now gone instead of resurrecting orphans.
        final roomIds = _roomRepository.rooms.map((r) => r.id).toSet();
        _regularSchedules = schedules
            .where((s) => s.roomId.isEmpty || roomIds.contains(s.roomId))
            .toList();
      } else {
        _regularSchedules = schedules;
      }
    }
    if (blackouts != null) {
      if (staleList) {
        final roomIds = _roomRepository.rooms.map((r) => r.id).toSet();
        _blackoutPeriods = blackouts
            .where((b) => b.roomId == null || roomIds.contains(b.roomId))
            .toList();
      } else {
        _blackoutPeriods = blackouts;
      }
    }
    if (bookings != null) _bookings = bookings;
    if (notifRes != null) {
      _notifications = notifRes.items;
      _unreadNotificationCount = notifRes.unreadCount;
    }
    await _persist(session: session);
    if (SessionRepository.isCurrent(session)) {
      _syncing = false;
      update();
    }
  }

  /// Jumlah permohonan peminjaman yang masih menunggu persetujuan
  int get pendingCount =>
      _bookings.where((b) => b.status == BookingStatus.pending).length;

  /// Jumlah peminjaman disetujui yang kegiatannya berlangsung hari ini
  int get approvedTodayCount {
    final now = DateTime.now();
    return _bookings.where((b) {
      return b.status == BookingStatus.approved &&
          b.date.year == now.year &&
          b.date.month == now.month &&
          b.date.day == now.day;
    }).length;
  }

  /// Jumlah ruangan yang berstatus aktif
  int get activeRoomCount => _roomRepository.activeCount;

  /// Seluruh peminjaman milik seorang mahasiswa berdasarkan NIM
  List<Booking> bookingsForUser(String nim) =>
      _bookings.where((b) => b.userNim == nim).toList();

  // ==========================================
  // ROOM METHODS
  // ==========================================

  /// Mengambil data ruangan berdasarkan ID
  Room? getRoomById(String id) => _roomRepository.getRoomById(id);

  /// Menambah ruangan baru setelah server mengonfirmasi (lihat [RoomRepository]).
  Future<void> addRoom(Room room) => _roomRepository.addRoom(room);

  /// Memperbarui ruangan setelah server mengonfirmasi (lihat [RoomRepository]).
  Future<void> updateRoom(Room room) => _roomRepository.updateRoom(room);

  /// Mengubah status aktif/nonaktif ruangan setelah server mengonfirmasi.
  Future<void> toggleRoomStatus(String roomId, {bool? isActive}) =>
      _roomRepository.toggleRoomStatus(roomId, isActive: isActive);

  /// Menghapus ruangan setelah server mengonfirmasi, lalu membuang kelas dan
  /// blackout khusus ruangan itu. Blackout global tidak pernah ikut terhapus.
  Future<void> deleteRoom(String roomId) async {
    final wasPresent = _roomRepository.getRoomById(roomId) != null;
    await _roomRepository.deleteRoom(roomId);
    // Refused or superseded deletes keep the cache; only a confirmed removal
    // cascades to the dependent rows.
    final removed = wasPresent && _roomRepository.getRoomById(roomId) == null;
    if (!removed) return;
    _regularSchedules.removeWhere((s) => s.roomId == roomId);
    _blackoutPeriods.removeWhere((bo) => bo.roomId == roomId);
    update();
    _save();
  }

  // ==========================================
  // REGULAR SCHEDULE METHODS
  // ==========================================

  /// Mengambil seluruh jadwal kuliah untuk ruangan tertentu
  List<RegularSchedule> getSchedulesByRoomId(String roomId) {
    return _regularSchedules.where((s) => s.roomId == roomId).toList();
  }

  static bool _isWriteRefusal(ApiException error) =>
      error.kind == ApiErrorKind.conflict ||
      error.kind == ApiErrorKind.validation ||
      error.kind == ApiErrorKind.authentication ||
      error.kind == ApiErrorKind.forbidden;

  /// Menambah jadwal kuliah reguler baru setelah server mengonfirmasi.
  ///
  /// The draft is ID-free: the server assigns the ID and room label. A refused
  /// save rethrows without inventing a row; a lost response rereads the list
  /// and adopts an exact match once.
  Future<void> addRegularSchedule(RegularSchedule schedule) async {
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      return addRegularScheduleInput(ClassInput.fromSchedule(schedule));
    }
    _regularSchedules.add(schedule);
    update();
    _save();
  }

  /// ID-free class create from a form draft.
  ///
  /// Remote: the server assigns the row ID and room label. Offline cache (and
  /// tests): the row is stored locally with the catalog room name so no room
  /// name is lost.
  Future<void> addRegularScheduleInput(ClassInput input) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      final room = getRoomById(input.roomId);
      if (room == null) {
        throw ApiException(
          'Room ${input.roomId} is not in the catalog',
          kind: ApiErrorKind.validation,
        );
      }
      _regularSchedules.add(
        RegularSchedule(
          id: 'sched-${DateTime.now().microsecondsSinceEpoch}',
          roomId: input.roomId,
          roomName: room.name,
          courseCode: input.courseCode,
          courseName: input.courseName,
          lecturerName: input.lecturerName,
          classGroup: input.classGroup,
          dayOfWeek: input.dayOfWeek,
          startTime: input.startTime,
          endTime: input.endTime,
          semester: input.semester,
          isActive: input.isActive,
        ),
      );
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    RegularSchedule? created;
    try {
      created = await _scheduleApi.createScheduleInput(input);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final list = await _scheduleApi.getSchedules();
      if (!SessionRepository.isCurrent(session)) return;
      for (final s in list) {
        if (s.roomId == input.roomId &&
            s.courseCode == input.courseCode &&
            s.courseName == input.courseName &&
            s.lecturerName == input.lecturerName &&
            s.classGroup == input.classGroup &&
            s.dayOfWeek == input.dayOfWeek &&
            s.startTime == input.startTime &&
            s.endTime == input.endTime &&
            s.semester == input.semester &&
            s.isActive == input.isActive) {
          created = s;
          break;
        }
      }
      if (created == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    _regularSchedules.add(created);
    update();
    _save();
  }

  /// Memperbarui jadwal kuliah reguler setelah server mengonfirmasi.
  Future<void> updateRegularSchedule(RegularSchedule schedule) async {
    final index = _regularSchedules.indexWhere((s) => s.id == schedule.id);
    if (index == -1) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _regularSchedules[index] = schedule;
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    RegularSchedule? saved;
    try {
      saved = await _scheduleApi.updateSchedule(schedule);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final list = await _scheduleApi.getSchedules();
      if (!SessionRepository.isCurrent(session)) return;
      for (final s in list) {
        if (s.id == schedule.id && _sameScheduleFields(s, schedule)) {
          saved = s;
          break;
        }
      }
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    final idx = _regularSchedules.indexWhere((s) => s.id == saved!.id);
    if (idx == -1) return;
    _regularSchedules[idx] = saved;
    update();
    _save();
  }

  /// Menghapus jadwal kuliah reguler setelah server mengonfirmasi.
  Future<void> deleteRegularSchedule(String scheduleId) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _regularSchedules.removeWhere((s) => s.id == scheduleId);
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    try {
      await _scheduleApi.deleteSchedule(scheduleId);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      if (error.kind != ApiErrorKind.notFound) {
        final list = await _scheduleApi.getSchedules();
        if (!SessionRepository.isCurrent(session)) return;
        if (list.any((s) => s.id == scheduleId)) rethrow;
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _regularSchedules.removeWhere((s) => s.id == scheduleId);
    update();
    _save();
  }

  /// Mengubah status aktif/nonaktif jadwal setelah server mengonfirmasi.
  ///
  /// A lost response rereads the list and only applies the toggle when the
  /// server shows the desired state; the toggle is never repeated blindly.
  Future<void> toggleRegularScheduleStatus(
    String scheduleId, {
    bool? isActive,
  }) async {
    final index = _regularSchedules.indexWhere((s) => s.id == scheduleId);
    if (index == -1) return;
    final current = _regularSchedules[index];
    final desired = isActive ?? !current.isActive;
    if (current.isActive == desired) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _regularSchedules[index] = current.copyWith(isActive: desired);
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    RegularSchedule? saved;
    try {
      saved = await _scheduleApi.toggleScheduleStatus(scheduleId);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final list = await _scheduleApi.getSchedules();
      if (!SessionRepository.isCurrent(session)) return;
      for (final s in list) {
        if (s.id == scheduleId && s.isActive == desired) {
          saved = s;
          break;
        }
      }
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    final idx = _regularSchedules.indexWhere((s) => s.id == scheduleId);
    if (idx == -1) return;
    _regularSchedules[idx] = saved;
    update();
    _save();
  }

  static bool _sameScheduleFields(RegularSchedule a, RegularSchedule b) =>
      a.roomId == b.roomId &&
      a.courseCode == b.courseCode &&
      a.courseName == b.courseName &&
      a.lecturerName == b.lecturerName &&
      a.classGroup == b.classGroup &&
      a.dayOfWeek == b.dayOfWeek &&
      a.startTime == b.startTime &&
      a.endTime == b.endTime &&
      a.semester == b.semester &&
      a.isActive == b.isActive;

  // ==========================================
  // BLACKOUT PERIOD METHODS
  // ==========================================

  /// Mengambil periode blackout yang berlaku untuk ruangan tertentu
  /// (termasuk blackout global yang berlaku untuk seluruh ruangan)
  List<BlackoutPeriod> getBlackoutsForRoom(String roomId) {
    return _blackoutPeriods.where((bo) {
      return bo.appliesToAllRooms || bo.roomId == roomId;
    }).toList();
  }

  /// Menambah periode blackout baru setelah server mengonfirmasi.
  Future<void> addBlackoutPeriod(BlackoutPeriod period) async {
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      return addBlackoutInput(ClosureInput.fromPeriod(period));
    }
    _blackoutPeriods.add(period);
    update();
    _save();
  }

  /// ID-free closure create from a form draft.
  ///
  /// Remote: the server assigns the row ID and room label; civil dates travel
  /// as `YYYY-MM-DD`. Offline cache (and tests): the row is stored locally
  /// with the catalog room label (or the campus-wide label).
  Future<void> addBlackoutInput(ClosureInput input) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      final start = CampusTime.parseCivilDate(input.startDate);
      final end = CampusTime.parseCivilDate(input.endDate);
      if (start == null || end == null || end.isBefore(start)) {
        throw ApiException(
          'Closure dates must be valid YYYY-MM-DD and end not before start',
          kind: ApiErrorKind.validation,
        );
      }
      String roomName = 'Semua Ruangan';
      if (!input.appliesToAllRooms) {
        final room = getRoomById(input.roomId!);
        if (room == null) {
          throw ApiException(
            'Room ${input.roomId} is not in the catalog',
            kind: ApiErrorKind.validation,
          );
        }
        roomName = room.name;
      }
      _blackoutPeriods.add(
        BlackoutPeriod(
          id: 'bo-${DateTime.now().microsecondsSinceEpoch}',
          roomId: input.appliesToAllRooms ? null : input.roomId,
          roomName: roomName,
          title: input.title,
          reason: input.reason,
          startDate: start,
          endDate: end,
          isActive: input.isActive,
          createdBy: input.createdBy,
        ),
      );
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    BlackoutPeriod? created;
    try {
      created = await _blackoutApi.createBlackoutInput(input);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final list = await _blackoutApi.getBlackouts();
      if (!SessionRepository.isCurrent(session)) return;
      for (final b in list) {
        if (b.roomId == input.roomId &&
            b.title == input.title &&
            b.reason == input.reason &&
            CampusTime.formatCivil(b.startDate) == input.startDate &&
            CampusTime.formatCivil(b.endDate) == input.endDate &&
            b.isActive == input.isActive &&
            b.createdBy == input.createdBy) {
          created = b;
          break;
        }
      }
      if (created == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    _blackoutPeriods.add(created);
    update();
    _save();
  }

  /// Memperbarui periode blackout setelah server mengonfirmasi.
  Future<void> updateBlackoutPeriod(
    BlackoutPeriod period, {
    bool preserveScope = false,
  }) async {
    final index = _blackoutPeriods.indexWhere((b) => b.id == period.id);
    if (index == -1) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _blackoutPeriods[index] = period;
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    BlackoutPeriod? saved;
    try {
      saved = await _blackoutApi.updateBlackout(
        period,
        preserveScope: preserveScope,
      );
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final list = await _blackoutApi.getBlackouts();
      if (!SessionRepository.isCurrent(session)) return;
      for (final b in list) {
        if (b.id == period.id && _sameClosureFields(b, period)) {
          saved = b;
          break;
        }
      }
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    final idx = _blackoutPeriods.indexWhere((b) => b.id == saved!.id);
    if (idx == -1) return;
    _blackoutPeriods[idx] = saved;
    update();
    _save();
  }

  /// Menghapus periode blackout setelah server mengonfirmasi.
  Future<void> deleteBlackoutPeriod(String periodId) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _blackoutPeriods.removeWhere((b) => b.id == periodId);
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    try {
      await _blackoutApi.deleteBlackout(periodId);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      if (error.kind != ApiErrorKind.notFound) {
        final list = await _blackoutApi.getBlackouts();
        if (!SessionRepository.isCurrent(session)) return;
        if (list.any((b) => b.id == periodId)) rethrow;
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _blackoutPeriods.removeWhere((b) => b.id == periodId);
    update();
    _save();
  }

  /// Mengubah status aktif/nonaktif periode blackout setelah konfirmasi.
  Future<void> toggleBlackoutStatus(String periodId, {bool? isActive}) async {
    final index = _blackoutPeriods.indexWhere((b) => b.id == periodId);
    if (index == -1) return;
    final current = _blackoutPeriods[index];
    final desired = isActive ?? !current.isActive;
    if (current.isActive == desired) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _blackoutPeriods[index] = current.copyWith(isActive: desired);
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    BlackoutPeriod? saved;
    try {
      saved = await _blackoutApi.toggleBlackoutStatus(periodId);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final list = await _blackoutApi.getBlackouts();
      if (!SessionRepository.isCurrent(session)) return;
      for (final b in list) {
        if (b.id == periodId && b.isActive == desired) {
          saved = b;
          break;
        }
      }
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    final idx = _blackoutPeriods.indexWhere((b) => b.id == periodId);
    if (idx == -1) return;
    _blackoutPeriods[idx] = saved;
    update();
    _save();
  }

  static bool _sameClosureFields(BlackoutPeriod a, BlackoutPeriod b) =>
      a.roomId == b.roomId &&
      a.title == b.title &&
      a.reason == b.reason &&
      CampusTime.formatCivil(a.startDate) ==
          CampusTime.formatCivil(b.startDate) &&
      CampusTime.formatCivil(a.endDate) == CampusTime.formatCivil(b.endDate) &&
      a.isActive == b.isActive &&
      a.createdBy == b.createdBy;

  // ==========================================
  // AVAILABILITY
  // ==========================================

  /// Mengubah string jam 'HH:mm' menjadi total menit sejak tengah malam.
  static int toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return 0;
    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = int.tryParse(parts[1]) ?? 0;
    return hour * 60 + minute;
  }

  /// Mengecek apakah suatu slot waktu pada ruangan tertentu masih kosong
  /// (tidak terkena jadwal kuliah reguler, peminjaman disetujui, atau blackout).
  bool isSlotAvailable(
    String roomId,
    DateTime date,
    int startMinute,
    int endMinute,
  ) {
    if (startMinute >= endMinute) return false;

    final room = getRoomById(roomId);
    if (room == null || !room.isActive) return false;

    // Terkena blackout?
    final blocked = getBlackoutsForRoom(roomId)
        .any((bo) => bo.containsDate(date));
    if (blocked) return false;

    bool overlaps(int otherStart, int otherEnd) =>
        startMinute < otherEnd && otherStart < endMinute;

    // Bentrok jadwal kuliah reguler pada hari yang sama?
    final weekday = date.weekday; // 1 = Senin ... 7 = Minggu
    final clashWithClass = _regularSchedules.any((s) {
      if (s.roomId != roomId || !s.isActive) return false;
      if (s.dayOfWeek != weekday) return false;
      return overlaps(toMinutes(s.startTime), toMinutes(s.endTime));
    });
    if (clashWithClass) return false;

    // Bentrok peminjaman yang sudah disetujui?
    final clashWithBooking = _bookings.any((b) {
      if (b.roomId != roomId || b.status != BookingStatus.approved) {
        return false;
      }
      if (b.date.year != date.year ||
          b.date.month != date.month ||
          b.date.day != date.day) {
        return false;
      }
      return overlaps(toMinutes(b.startTime), toMinutes(b.endTime));
    });
    if (clashWithBooking) return false;

    return true;
  }

  // ==========================================
  // BOOKING METHODS
  // ==========================================

  /// Menambah permohonan peminjaman baru (dipanggil saat mahasiswa submit form)
  void addBooking(Booking booking) {
    _bookings.insert(0, booking);
    update();
    _save();
  }

  /// Mengajukan permohonan peminjaman ke backend (atau lokal jika offline).
  Future<Booking> submitBooking({
    required Room room,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) async {
    final session = SessionRepository.generation;
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      final created = await _bookingApi.createBooking(
        roomId: room.id,
        date: date,
        startTime: startTime,
        endTime: endTime,
        purpose: purpose,
      );
      if (!SessionRepository.isCurrent(session)) {
        throw const SessionSuperseded();
      }
      _bookings.insert(0, created);
      update();
      _save();
      SessionRepository.instance.refreshProfile().catchError((_) {});
      return created;
    }

    final localBooking = Booking(
      id: 'book-${DateTime.now().millisecondsSinceEpoch}',
      roomId: room.id,
      roomName: room.name,
      building: room.building,
      userName: SessionRepository.instance.currentUser?.name ?? '',
      userNim: SessionRepository.instance.currentUser?.identityNumber ?? '',
      date: date,
      startTime: startTime,
      endTime: endTime,
      purpose: purpose,
      status: BookingStatus.pending,
      createdAt: DateTime.now(),
    );
    addBooking(localBooking);
    return localBooking;
  }

  /// Menyetujui permohonan peminjaman (dipanggil saat admin approve)
  void approveBooking(String bookingId) {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index != -1) {
      final current = _bookings[index];
      _bookings[index] = current.copyWith(
        status: BookingStatus.approved,
        rejectionReason: null,
      );
      update();
      _save();
      if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
        _bookingApi.approveBooking(bookingId).catchError((_) => current);
      }
    }
  }

  /// Menolak permohonan peminjaman dengan alasan wajib (dipanggil saat admin reject)
  void rejectBooking(String bookingId, String reason) {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index != -1) {
      final current = _bookings[index];
      final cleanReason = reason.trim().isEmpty
          ? 'Tidak memenuhi ketentuan'
          : reason.trim();
      _bookings[index] = current.copyWith(
        status: BookingStatus.rejected,
        rejectionReason: cleanReason,
      );
      update();
      _save();
      if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
        _bookingApi
            .rejectBooking(bookingId, cleanReason)
            .catchError((_) => current);
      }
    }
  }

  /// Menyimpan hasil inspeksi kondisi ruangan oleh admin
  Future<void> inspectBooking(
    String bookingId,
    String inspectionStatus, {
    String? notes,
  }) async {
    final session = SessionRepository.generation;
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index != -1) {
      _bookings[index] = _bookings[index].copyWith(
        inspectionStatus: inspectionStatus,
        inspectionNotes: notes,
      );
      update();
      _save();
    }
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      try {
        final updated = await _bookingApi.inspectBooking(
          bookingId,
          inspectionStatus: inspectionStatus,
          inspectionNotes: notes,
        );
        if (!SessionRepository.isCurrent(session)) return;
        final idx = _bookings.indexWhere((b) => b.id == bookingId);
        if (idx != -1) {
          _bookings[idx] = updated;
          update();
          _save();
        }
      } catch (_) {}
    }
  }

  Future<void> markNotificationRead(String id) async {
    final idx = _notifications.indexWhere((n) => n.id == id);
    if (idx != -1 && !_notifications[idx].isRead) {
      _notifications[idx] = _notifications[idx].copyWith(isRead: true);
      if (_unreadNotificationCount > 0) _unreadNotificationCount--;
      update();
    }
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      _notificationApi.markNotificationRead(id).catchError((_) {});
    }
  }

  Future<void> markAllNotificationsRead() async {
    _notifications = _notifications
        .map((n) => n.copyWith(isRead: true))
        .toList();
    _unreadNotificationCount = 0;
    update();
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      _notificationApi.markAllNotificationsRead().catchError((_) {});
    }
  }

  /// Menambahkan foto kondisi ruangan sebelum atau sesudah penggunaan
  void updatePhotos(
    String bookingId, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
    String? predictedLayout,
    double? cvConfidence,
  }) {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index != -1) {
      _bookings[index] = _bookings[index].copyWith(
        beforePhotoUrl: beforePhotoUrl ?? _bookings[index].beforePhotoUrl,
        afterPhotoUrl: afterPhotoUrl ?? _bookings[index].afterPhotoUrl,
        predictedLayout: predictedLayout ?? _bookings[index].predictedLayout,
        cvConfidence: cvConfidence ?? _bookings[index].cvConfidence,
      );
      update();
      _save();
      if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
        _bookingApi
            .updateBookingPhotos(
              bookingId,
              beforePhotoUrl: beforePhotoUrl,
              afterPhotoUrl: afterPhotoUrl,
            )
            .catchError(
              (_) => _bookings.firstWhere(
                (b) => b.id == bookingId,
                orElse: () => _bookings[index],
              ),
            );
      }
    }
  }
}
