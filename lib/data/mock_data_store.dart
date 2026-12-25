import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_ports.dart';
import '../feature/notifications/data/models/app_notification.dart';
import '../feature/rooms/controllers/room_catalog_controller.dart';
import '../feature/schedules/data/models/blackout_period.dart';
import '../feature/bookings/data/models/booking.dart';
import '../feature/schedules/data/models/regular_schedule.dart';
import '../feature/rooms/data/models/room.dart';
import 'repositories/booking_repository.dart';
import 'repositories/room_repository.dart';
import 'repositories/schedule_repository.dart';
import 'repositories/session_repository.dart';
import 'services/notification_service.dart';
import 'services/room_service.dart';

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
  }

  RoomRepository get _roomRepository => RoomRepository.instance;

  /// Classes and closures are owned by [ScheduleRepository]; the store only
  /// forwards so legacy callers and tests keep working during the handoff.
  ScheduleRepository get _schedules => ScheduleRepository.instance;

  /// Bookings are owned by [BookingRepository]; the store only forwards so
  /// legacy callers and tests keep working during the handoff.
  BookingRepository get _bookingRepository => BookingRepository.instance;

  static MockDataStore? _instance;

  /// Sumber operasi backend; tes mengganti binding ini dengan fake.
  RoomApi get _roomApi => Get.find<RoomApi>();
  NotificationApi get _notificationApi => Get.find<NotificationApi>();

  /// Mengganti operasi backend (dipakai tes sebelum store disentuh).
  /// Mengosongkan seluruh data di memori tanpa menyentuh SharedPreferences.
  void clearForTest() {
    _roomRepository.reset();
    _schedules.clearForTest();
    _bookingRepository.clearForTest();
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
    await _bookingRepository.load();
    await _schedules.load();

    update();
  }

  /// Menghapus seluruh data cache lokal (dipanggil saat logout).
  Future<void> clear() async {
    _roomRepository.reset();
    await _schedules.clear();
    await _bookingRepository.clear();
    _notifications = [];
    _unreadNotificationCount = 0;
    _failedReads.clear();
    _roomsConfirmed = false;
    _syncing = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRooms);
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
    try {
      final p = await SharedPreferences.getInstance();
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kRooms, rooms);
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

  /// Daftar seluruh permohonan peminjaman (dimiliki [BookingRepository]).
  List<Booking> get bookings => _bookingRepository.bookings;

  /// Daftar seluruh jadwal perkuliahan reguler mingguan
  List<RegularSchedule> get regularSchedules => _schedules.schedules;

  /// Daftar seluruh periode blackout/pemblokiran ruangan
  List<BlackoutPeriod> get blackoutPeriods => _schedules.blackouts;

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
        read(_readSchedules, () async {
          if (!await _schedules.refreshSchedules()) {
            throw StateError('Schedule read failed');
          }
          return true;
        }),
      if (targets.contains(_readBlackouts))
        read(_readBlackouts, () async {
          if (!await _schedules.refreshBlackouts()) {
            throw StateError('Blackout read failed');
          }
          return true;
        }),
      if (targets.contains(_readBookings))
        read(_readBookings, () async {
          if (!await _bookingRepository.refreshBookings()) {
            throw StateError('Booking read failed');
          }
          return true;
        }),
      if (targets.contains(_readNotifications))
        read(_readNotifications, _notificationApi.getNotifications),
    ]);
    if (!SessionRepository.isCurrent(session)) return;
    var i = 0;
    final roomsResult = targets.contains(_readRooms)
        ? results[i++] as List<Room>?
        : null;
    // Class and closure reads are adopted by ScheduleRepository itself.
    if (targets.contains(_readSchedules)) i++;
    if (targets.contains(_readBlackouts)) i++;
    if (targets.contains(_readBookings)) i++;
    final notifRes = targets.contains(_readNotifications)
        ? results[i++] as ({List<AppNotification> items, int unreadCount})?
        : null;

    if (roomsResult != null) {
      _roomRepository.replaceFromServer(roomsResult, since: roomRevision);
      _roomsConfirmed = true;
    }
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
  int get pendingCount => _bookingRepository.pendingCount;

  /// Jumlah peminjaman disetujui yang kegiatannya berlangsung hari ini
  int get approvedTodayCount => _bookingRepository.approvedTodayCount;

  /// Jumlah ruangan yang berstatus aktif
  int get activeRoomCount => _roomRepository.activeCount;

  /// Seluruh peminjaman milik seorang mahasiswa berdasarkan NIM
  List<Booking> bookingsForUser(String nim) =>
      _bookingRepository.bookingsForUser(nim);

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

  /// Menghapus ruangan setelah server mengonfirmasi. Kelas dan blackout khusus
  /// ruangan itu dibuang oleh [ScheduleRepository] saat menerima RoomChange.
  Future<void> deleteRoom(String roomId) => _roomRepository.deleteRoom(roomId);

  // ==========================================
  // REGULAR SCHEDULE METHODS (owned by ScheduleRepository)
  // ==========================================

  /// Mengambil seluruh jadwal kuliah untuk ruangan tertentu
  List<RegularSchedule> getSchedulesByRoomId(String roomId) =>
      _schedules.getSchedulesByRoomId(roomId);

  Future<void> addRegularSchedule(RegularSchedule schedule) =>
      _schedules.addRegularSchedule(schedule);

  Future<void> addRegularScheduleInput(ClassInput input) =>
      _schedules.addRegularScheduleInput(input);

  Future<void> updateRegularSchedule(RegularSchedule schedule) =>
      _schedules.updateRegularSchedule(schedule);

  Future<void> deleteRegularSchedule(String scheduleId) =>
      _schedules.deleteRegularSchedule(scheduleId);

  Future<void> toggleRegularScheduleStatus(
    String scheduleId, {
    bool? isActive,
  }) => _schedules.toggleRegularScheduleStatus(scheduleId, isActive: isActive);

  // ==========================================
  // BLACKOUT PERIOD METHODS (owned by ScheduleRepository)
  // ==========================================

  /// Mengambil periode blackout yang berlaku untuk ruangan tertentu
  /// (termasuk blackout global yang berlaku untuk seluruh ruangan)
  List<BlackoutPeriod> getBlackoutsForRoom(String roomId) =>
      _schedules.getBlackoutsForRoom(roomId);

  Future<void> addBlackoutPeriod(BlackoutPeriod period) =>
      _schedules.addBlackoutPeriod(period);

  Future<void> addBlackoutInput(ClosureInput input) =>
      _schedules.addBlackoutInput(input);

  Future<void> updateBlackoutPeriod(
    BlackoutPeriod period, {
    bool preserveScope = false,
  }) => _schedules.updateBlackoutPeriod(period, preserveScope: preserveScope);

  Future<void> deleteBlackoutPeriod(String periodId) =>
      _schedules.deleteBlackoutPeriod(periodId);

  Future<void> toggleBlackoutStatus(String periodId, {bool? isActive}) =>
      _schedules.toggleBlackoutStatus(periodId, isActive: isActive);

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
    final clashWithClass = _schedules.schedules.any((s) {
      if (s.roomId != roomId || !s.isActive) return false;
      if (s.dayOfWeek != weekday) return false;
      return overlaps(toMinutes(s.startTime), toMinutes(s.endTime));
    });
    if (clashWithClass) return false;

    // Bentrok peminjaman yang sudah disetujui?
    final clashWithBooking = _bookingRepository.bookings.any((b) {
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
  // BOOKING METHODS (owned by BookingRepository)
  // ==========================================

  /// Menambah permohonan peminjaman baru (dipanggil saat mahasiswa submit form)
  void addBooking(Booking booking) => _bookingRepository.addBooking(booking);

  /// Mengajukan permohonan peminjaman ke backend (lihat [BookingRepository]).
  Future<Booking> submitBooking({
    required Room room,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) => _bookingRepository.submitBooking(
    roomId: room.id,
    date: date,
    startTime: startTime,
    endTime: endTime,
    purpose: purpose,
  );

  /// Menyetujui permohonan peminjaman setelah server mengonfirmasi.
  Future<void> approveBooking(String bookingId) =>
      _bookingRepository.approveBooking(bookingId);

  /// Menolak permohonan peminjaman dengan alasan wajib setelah konfirmasi.
  Future<void> rejectBooking(String bookingId, String reason) =>
      _bookingRepository.rejectBooking(bookingId, reason);

  /// Menyimpan hasil inspeksi kondisi ruangan oleh admin setelah konfirmasi.
  Future<void> inspectBooking(
    String bookingId,
    String inspectionStatus, {
    String? notes,
  }) => _bookingRepository.inspectBooking(
    bookingId,
    inspectionStatus,
    notes: notes,
  );

  /// Menambahkan foto kondisi ruangan sebelum atau sesudah penggunaan.
  void updatePhotos(
    String bookingId, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
    String? predictedLayout,
    double? cvConfidence,
  }) => _bookingRepository.updatePhotos(
    bookingId,
    beforePhotoUrl: beforePhotoUrl,
    afterPhotoUrl: afterPhotoUrl,
    predictedLayout: predictedLayout,
    cvConfidence: cvConfidence,
  );
}
