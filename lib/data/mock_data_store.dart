import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_notification.dart';
import '../models/blackout_period.dart';
import '../models/booking.dart';
import '../models/regular_schedule.dart';
import '../models/room.dart';
import 'api_client.dart';
import 'api_ports.dart';
import 'auth_store.dart';
import 'repositories/session_repository.dart';

/// Single source of truth aplikasi SINI-GAN.
/// Menyimpan seluruh data (ruangan, peminjaman, jadwal kuliah, dan blackout) di memori
/// dan mem-persistensinya secara lokal melalui [SharedPreferences] dalam format JSON.
/// Menggunakan [GetxController] agar perubahan data langsung reaktif tercermin pada
/// seluruh layar aplikasi yang mendengarkan instance ini.
class MockDataStore extends GetxController {
  MockDataStore._internal() {
    registerProductionServices();
    _rooms = [];
    _bookings = [];
    _regularSchedules = [];
    _blackoutPeriods = [];
  }

  static MockDataStore? _instance;

  /// Sumber operasi backend; tes mengganti binding ini dengan fake.
  DataApi get _api => Get.find<DataApi>();

  /// True pada implementasi produksi (berbasis jaringan), false pada fake tes.
  bool get _remote => _api is ApiClientDataApi;

  /// Mengganti operasi backend (dipakai tes sebelum store disentuh).
  /// Mengosongkan seluruh data di memori tanpa menyentuh SharedPreferences.
  void clearForTest() {
    _rooms = [];
    _bookings = [];
    _regularSchedules = [];
    _blackoutPeriods = [];
    _notifications = [];
    _unreadNotificationCount = 0;
    update();
  }

  static void bindDataApi(DataApi api) {
    if (Get.isRegistered<DataApi>()) Get.delete<DataApi>(force: true);
    Get.put<DataApi>(api, permanent: true);
  }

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

  late List<Room> _rooms;
  late List<Booking> _bookings;
  late List<RegularSchedule> _regularSchedules;
  late List<BlackoutPeriod> _blackoutPeriods;
  List<AppNotification> _notifications = [];
  int _unreadNotificationCount = 0;
  bool isSyncing = false;

  // ==========================================
  // PERSISTENCE
  // ==========================================

  /// Memuat data cache dari penyimpanan lokal.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    _rooms = _decodeList(prefs.getString(_kRooms), Room.fromJson) ?? [];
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
    _rooms = [];
    _bookings = [];
    _regularSchedules = [];
    _blackoutPeriods = [];
    _notifications = [];
    _unreadNotificationCount = 0;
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
    final rooms = jsonEncode(_rooms.map((r) => r.toJson()).toList());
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

  /// Daftar seluruh ruangan kampus
  List<Room> get rooms => List.unmodifiable(_rooms);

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

  /// Sinkronisasi seluruh data dari backend API jika sudah login ke server.
  Future<void> syncFromServer() async {
    if (!AuthStore.instance.isAuthenticatedWithServer) return;
    final session = SessionRepository.generation;
    isSyncing = true;
    update();
    try {
      final results = await Future.wait([
        _api.getRooms(),
        _api.getSchedules(),
        _api.getBlackouts(),
        _api.getBookings(),
        _api.getNotifications(),
      ]);
      if (!SessionRepository.isCurrent(session)) return;

      final roomsResult = results[0] as List<Room>;
      _rooms = roomsResult;
      _regularSchedules = results[1] as List<RegularSchedule>;
      _blackoutPeriods = results[2] as List<BlackoutPeriod>;
      _bookings = results[3] as List<Booking>;
      final notifRes =
          results[4] as ({List<AppNotification> items, int unreadCount});
      _notifications = notifRes.items;
      _unreadNotificationCount = notifRes.unreadCount;

      await _persist(session: session);
    } catch (_) {
      // Keep cached/local data if network fails
    } finally {
      if (SessionRepository.isCurrent(session)) {
        isSyncing = false;
        update();
      }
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
  int get activeRoomCount => _rooms.where((r) => r.isActive).length;

  /// Seluruh peminjaman milik seorang mahasiswa berdasarkan NIM
  List<Booking> bookingsForUser(String nim) =>
      _bookings.where((b) => b.userNim == nim).toList();

  // ==========================================
  // ROOM METHODS
  // ==========================================

  /// Mengambil data ruangan berdasarkan ID
  Room? getRoomById(String id) {
    try {
      return _rooms.firstWhere((r) => r.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Menambah ruangan baru setelah server mengonfirmasi (ID dari server).
  ///
  /// A refused create (validation/conflict/auth) rethrows and invents no row.
  /// A lost response rereads the room list and adopts the created room once,
  /// otherwise rethrows so the form can keep the input for retry.
  Future<void> addRoom(Room room) async {
    if (!(AuthStore.instance.isAuthenticatedWithServer && _remote)) {
      _rooms.add(room);
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    Room? created;
    try {
      created = await _api.createRoom(room);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final rooms = await _api.getRooms();
      if (!SessionRepository.isCurrent(session)) return;
      for (final r in rooms) {
        final known = _rooms.any((c) => c.id == r.id);
        if (!known &&
            r.name == room.name &&
            r.building == room.building &&
            r.floor == room.floor &&
            r.capacity == room.capacity) {
          created = r;
          break;
        }
      }
      if (created == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    _rooms.add(created);
    update();
    _save();
  }

  /// Memperbarui ruangan setelah server mengonfirmasi.
  ///
  /// A refused edit rethrows and keeps the old row. A lost response rereads
  /// the list: only an exact match of the requested fields is adopted, never
  /// a blind resend.
  Future<void> updateRoom(Room room) async {
    final index = _rooms.indexWhere((r) => r.id == room.id);
    if (index == -1) return;
    if (!(AuthStore.instance.isAuthenticatedWithServer && _remote)) {
      _rooms[index] = room;
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    Room? saved;
    try {
      saved = await _api.updateRoom(room);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final rooms = await _api.getRooms();
      if (!SessionRepository.isCurrent(session)) return;
      for (final r in rooms) {
        if (r.id == room.id && _sameRoomFields(r, room)) {
          saved = r;
          break;
        }
      }
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    final idx = _rooms.indexWhere((r) => r.id == saved!.id);
    if (idx == -1) return;
    _rooms[idx] = saved;
    update();
    _save();
  }

  /// Mengubah status aktif/nonaktif ruangan setelah server mengonfirmasi.
  ///
  /// A lost response rereads the list and only applies the toggle when the
  /// server shows the desired state; the toggle request is never repeated.
  Future<void> toggleRoomStatus(String roomId, {bool? isActive}) async {
    final index = _rooms.indexWhere((r) => r.id == roomId);
    if (index == -1) return;
    final current = _rooms[index];
    final desired = isActive ?? !current.isActive;
    if (current.isActive == desired) return;
    if (!(AuthStore.instance.isAuthenticatedWithServer && _remote)) {
      _rooms[index] = current.copyWith(isActive: desired);
      update();
      _save();
      return;
    }
    final session = SessionRepository.generation;
    Room? saved;
    try {
      saved = await _api.toggleRoomStatus(roomId);
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      final rooms = await _api.getRooms();
      if (!SessionRepository.isCurrent(session)) return;
      for (final r in rooms) {
        if (r.id == roomId && r.isActive == desired) {
          saved = r;
          break;
        }
      }
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    final idx = _rooms.indexWhere((r) => r.id == roomId);
    if (idx == -1) return;
    _rooms[idx] = saved;
    update();
    _save();
  }

  static bool _isWriteRefusal(ApiException error) =>
      error.kind == ApiErrorKind.conflict ||
      error.kind == ApiErrorKind.validation ||
      error.kind == ApiErrorKind.authentication ||
      error.kind == ApiErrorKind.forbidden;

  static bool _sameRoomFields(Room a, Room b) =>
      a.name == b.name &&
      a.building == b.building &&
      a.floor == b.floor &&
      a.capacity == b.capacity &&
      a.isActive == b.isActive &&
      a.targetLayout == b.targetLayout &&
      a.description == b.description &&
      a.locationNotes == b.locationNotes &&
      a.imageUrl == b.imageUrl &&
      a.facilities.join(',') == b.facilities.join(',');

  /// Menghapus ruangan dari master data setelah server mengonfirmasi.
  ///
  /// A refused deletion (e.g. 409 conflict) rethrows and keeps local rows. A
  /// lost response rereads the room list to confirm absence before dropping
  /// cascaded classes and room closures (global closures are never removed).
  Future<void> deleteRoom(String roomId) async {
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      final session = SessionRepository.generation;
      try {
        await _api.deleteRoom(roomId);
      } on ApiException catch (error) {
        if (_isWriteRefusal(error)) rethrow;
        if (error.kind != ApiErrorKind.notFound) {
          // Response was lost or failed: reread before assuming absence.
          final rooms = await _api.getRooms();
          if (!SessionRepository.isCurrent(session)) return;
          if (rooms.any((r) => r.id == roomId)) rethrow;
        }
      }
      if (!SessionRepository.isCurrent(session)) return;
    }
    _rooms.removeWhere((r) => r.id == roomId);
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

  /// Menambah jadwal kuliah reguler baru
  void addRegularSchedule(RegularSchedule schedule) {
    _regularSchedules.add(schedule);
    update();
    _save();
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      final session = SessionRepository.generation;
      _api
          .createSchedule(schedule)
          .then((created) {
            if (!SessionRepository.isCurrent(session)) return;
            final idx = _regularSchedules.indexWhere(
              (s) => s.id == schedule.id,
            );
            if (idx != -1) {
              _regularSchedules[idx] = created;
              update();
              _save();
            }
          })
          .catchError((_) {});
    }
  }

  /// Memperbarui jadwal kuliah reguler yang sudah ada
  void updateRegularSchedule(RegularSchedule schedule) {
    final index = _regularSchedules.indexWhere((s) => s.id == schedule.id);
    if (index != -1) {
      _regularSchedules[index] = schedule;
      update();
      _save();
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api.updateSchedule(schedule).catchError((_) => schedule);
      }
    }
  }

  /// Menghapus jadwal kuliah reguler berdasarkan ID
  void deleteRegularSchedule(String scheduleId) {
    _regularSchedules.removeWhere((s) => s.id == scheduleId);
    update();
    _save();
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      _api.deleteSchedule(scheduleId).catchError((_) {});
    }
  }

  /// Mengubah status aktif/nonaktif jadwal perkuliahan reguler
  void toggleRegularScheduleStatus(String scheduleId) {
    final index = _regularSchedules.indexWhere((s) => s.id == scheduleId);
    if (index != -1) {
      final current = _regularSchedules[index];
      _regularSchedules[index] = current.copyWith(isActive: !current.isActive);
      update();
      _save();
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api.toggleScheduleStatus(scheduleId).catchError((_) => current);
      }
    }
  }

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

  /// Menambah periode blackout baru
  void addBlackoutPeriod(BlackoutPeriod period) {
    _blackoutPeriods.add(period);
    update();
    _save();
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      final session = SessionRepository.generation;
      _api
          .createBlackout(period)
          .then((created) {
            if (!SessionRepository.isCurrent(session)) return;
            final idx = _blackoutPeriods.indexWhere((bo) => bo.id == period.id);
            if (idx != -1) {
              _blackoutPeriods[idx] = created;
              update();
              _save();
            }
          })
          .catchError((_) {});
    }
  }

  /// Memperbarui periode blackout yang sudah ada
  void updateBlackoutPeriod(BlackoutPeriod period) {
    final index = _blackoutPeriods.indexWhere((bo) => bo.id == period.id);
    if (index != -1) {
      _blackoutPeriods[index] = period;
      update();
      _save();
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api.updateBlackout(period).catchError((_) => period);
      }
    }
  }

  /// Menghapus periode blackout berdasarkan ID
  void deleteBlackoutPeriod(String periodId) {
    _blackoutPeriods.removeWhere((bo) => bo.id == periodId);
    update();
    _save();
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      _api.deleteBlackout(periodId).catchError((_) {});
    }
  }

  /// Mengubah status aktif/nonaktif periode blackout
  void toggleBlackoutStatus(String periodId) {
    final index = _blackoutPeriods.indexWhere((bo) => bo.id == periodId);
    if (index != -1) {
      final current = _blackoutPeriods[index];
      _blackoutPeriods[index] = current.copyWith(isActive: !current.isActive);
      update();
      _save();
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api.toggleBlackoutStatus(periodId).catchError((_) => current);
      }
    }
  }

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
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      final created = await _api.createBooking(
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
      AuthStore.instance.refreshProfile().catchError((_) {});
      return created;
    }

    final localBooking = Booking(
      id: 'book-${DateTime.now().millisecondsSinceEpoch}',
      roomId: room.id,
      roomName: room.name,
      building: room.building,
      userName: AuthStore.instance.currentUser?.name ?? '',
      userNim: AuthStore.instance.currentUser?.identityNumber ?? '',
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
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api.approveBooking(bookingId).catchError((_) => current);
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
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api.rejectBooking(bookingId, cleanReason).catchError((_) => current);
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
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      try {
        final updated = await _api.inspectBooking(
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
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      _api.markNotificationRead(id).catchError((_) {});
    }
  }

  Future<void> markAllNotificationsRead() async {
    _notifications = _notifications
        .map((n) => n.copyWith(isRead: true))
        .toList();
    _unreadNotificationCount = 0;
    update();
    if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
      _api.markAllNotificationsRead().catchError((_) {});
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
      if (AuthStore.instance.isAuthenticatedWithServer && _remote) {
        _api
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
