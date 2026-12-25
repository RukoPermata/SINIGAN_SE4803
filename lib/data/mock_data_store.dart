import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/network/api_transport.dart';
import 'api_ports.dart';
import '../feature/notifications/data/models/app_notification.dart';
import '../feature/rooms/controllers/room_catalog_controller.dart';
import '../feature/schedules/data/models/blackout_period.dart';
import '../feature/bookings/data/models/booking.dart';
import '../feature/schedules/data/models/regular_schedule.dart';
import '../feature/rooms/data/models/room.dart';
import 'repositories/room_repository.dart';
import 'repositories/schedule_repository.dart';
import 'repositories/session_repository.dart';
import 'services/booking_service.dart';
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
    _bookings = [];
  }

  RoomRepository get _roomRepository => RoomRepository.instance;

  /// Classes and closures are owned by [ScheduleRepository]; the store only
  /// forwards so legacy callers and tests keep working during the handoff.
  ScheduleRepository get _schedules => ScheduleRepository.instance;

  static MockDataStore? _instance;

  /// Sumber operasi backend; tes mengganti binding ini dengan fake.
  RoomApi get _roomApi => Get.find<RoomApi>();
  BookingApi get _bookingApi => Get.find<BookingApi>();
  NotificationApi get _notificationApi => Get.find<NotificationApi>();

  /// True pada implementasi produksi (berbasis jaringan), false pada fake tes.
  bool get _remote => _roomApi is RemoteApi;

  /// Mengganti operasi backend (dipakai tes sebelum store disentuh).
  /// Mengosongkan seluruh data di memori tanpa menyentuh SharedPreferences.
  void clearForTest() {
    _roomRepository.reset();
    _schedules.clearForTest();
    _bookings = [];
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

  late List<Booking> _bookings;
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
    await _schedules.load();

    update();
  }

  /// Menghapus seluruh data cache lokal (dipanggil saat logout).
  Future<void> clear() async {
    _roomRepository.reset();
    await _schedules.clear();
    _bookings = [];
    _notifications = [];
    _unreadNotificationCount = 0;
    _failedReads.clear();
    _roomsConfirmed = false;
    _syncing = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRooms);
      await prefs.remove(_kBookings);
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
    try {
      final p = await SharedPreferences.getInstance();
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kRooms, rooms);
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kBookings, bookings);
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
        read(_readBookings, _bookingApi.getBookings),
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
    final bookings = targets.contains(_readBookings)
        ? results[i++] as List<Booking>?
        : null;
    final notifRes = targets.contains(_readNotifications)
        ? results[i++] as ({List<AppNotification> items, int unreadCount})?
        : null;

    if (roomsResult != null) {
      _roomRepository.replaceFromServer(roomsResult, since: roomRevision);
      _roomsConfirmed = true;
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

  /// Replaces the confirmed booking row by ID, including nulls.
  ///
  /// A confirmed server row is authoritative: every field (including a
  /// cleared rejection reason, photo or inspection note) replaces the local
  /// copy, so a decision can never leave a stale field behind.
  void _replaceBookingById(Booking updated) {
    final index = _bookings.indexWhere((b) => b.id == updated.id);
    if (index == -1) return;
    _bookings[index] = updated;
    update();
    _save();
  }

  /// Menyetujui permohonan peminjaman setelah server mengonfirmasi.
  ///
  /// Awaits the confirmed outcome: a refused approval rethrows and keeps the
  /// row pending, and a lost reply is reconciled by rereading the booking by
  /// ID rather than assuming success.
  Future<void> approveBooking(String bookingId) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index == -1) return;
    final current = _bookings[index];
    if (current.status != BookingStatus.pending) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceBookingById(
        current.copyWith(status: BookingStatus.approved, rejectionReason: null),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _bookingApi.approveBooking(bookingId);
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isBookingWriteRefusal(error)) rethrow;
      // Reply lost: reread the authoritative row by ID.
      saved = await _reconcileBooking(bookingId, session);
      if (saved == null) rethrow;
      if (saved.status != BookingStatus.approved) {
        throw ApiException(
          'Booking $bookingId was not approved',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceBookingById(saved);
  }

  /// Menolak permohonan peminjaman dengan alasan wajib setelah konfirmasi.
  Future<void> rejectBooking(String bookingId, String reason) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index == -1) return;
    final current = _bookings[index];
    if (current.status != BookingStatus.pending) return;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw ApiException(
        'A rejection reason is required',
        kind: ApiErrorKind.validation,
      );
    }
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceBookingById(
        current.copyWith(
          status: BookingStatus.rejected,
          rejectionReason: cleanReason,
        ),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _bookingApi.rejectBooking(bookingId, cleanReason);
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isBookingWriteRefusal(error)) rethrow;
      saved = await _reconcileBooking(bookingId, session);
      if (saved == null) rethrow;
      if (saved.status != BookingStatus.rejected ||
          saved.rejectionReason != cleanReason) {
        throw ApiException(
          'Booking $bookingId was not rejected as requested',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceBookingById(saved);
  }

  /// Menyimpan hasil inspeksi kondisi ruangan oleh admin setelah konfirmasi.
  ///
  /// Awaits the confirmed row: a refusal rethrows and leaves the previous
  /// inspection untouched, and a lost reply is reconciled by rereading by ID.
  Future<void> inspectBooking(
    String bookingId,
    String inspectionStatus, {
    String? notes,
  }) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index == -1) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceBookingById(
        _bookings[index].copyWith(
          inspectionStatus: inspectionStatus,
          inspectionNotes: notes,
        ),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _bookingApi.inspectBooking(
        bookingId,
        inspectionStatus: inspectionStatus,
        inspectionNotes: notes,
      );
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isBookingWriteRefusal(error)) rethrow;
      saved = await _reconcileBooking(bookingId, session);
      if (saved == null) rethrow;
      if (saved.inspectionStatus != inspectionStatus) {
        throw ApiException(
          'Inspection for $bookingId was not recorded',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceBookingById(saved);
  }

  /// Rereads one booking by ID after a lost response; null when gone or the
  /// session changed.
  Future<Booking?> _reconcileBooking(String bookingId, int session) async {
    try {
      final rows = await _bookingApi.getBookings();
      if (!SessionRepository.isCurrent(session)) return null;
      for (final row in rows) {
        if (row.id == bookingId) return row;
      }
    } catch (_) {}
    return null;
  }

  static bool _isBookingWriteRefusal(ApiException error) =>
      error.kind == ApiErrorKind.conflict ||
      error.kind == ApiErrorKind.validation ||
      error.kind == ApiErrorKind.authentication ||
      error.kind == ApiErrorKind.forbidden;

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
