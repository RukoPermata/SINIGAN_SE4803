import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/network/api_transport.dart';
import '../../core/helper/date_time_utils.dart';
import '../../feature/schedules/data/models/blackout_period.dart';
import '../../feature/schedules/data/models/regular_schedule.dart';
import '../services/blackout_service.dart';
import '../services/schedule_service.dart';
import 'room_repository.dart';
import 'session_repository.dart';

/// Published after a confirmed class or closure change, describing the
/// affected occupancy range. A null [roomId] means every room (global
/// closure). Classes carry [dayOfWeek]; closures carry an inclusive civil
/// [startDate]..[endDate] range.
class ScheduleChange {
  const ScheduleChange({
    this.roomId,
    this.dayOfWeek,
    this.startDate,
    this.endDate,
  });

  final String? roomId;
  final int? dayOfWeek;
  final DateTime? startDate;
  final DateTime? endDate;

  bool get affectsAllRooms => roomId == null;
}

/// Single owner of the class schedule and closure caches and every write.
///
/// Reads are independent (one failed endpoint never blocks the other) and a
/// room deletion or rename confirmed by [RoomRepository] reconciles both
/// collections, so no orphan or stale room label survives.
class ScheduleRepository extends GetxController {
  ScheduleRepository({
    ScheduleApi? scheduleApi,
    BlackoutApi? blackoutApi,
    RoomRepository? rooms,
  }) : _scheduleApiOverride = scheduleApi,
       _blackoutApiOverride = blackoutApi,
       _roomRepository = rooms ?? RoomRepository.instance {
    _roomRepository.watch(_onRoomChange);
  }

  final ScheduleApi? _scheduleApiOverride;
  final BlackoutApi? _blackoutApiOverride;
  final RoomRepository _roomRepository;

  static ScheduleRepository? _instance;

  static ScheduleRepository get instance {
    if (Get.isRegistered<ScheduleRepository>()) {
      return Get.find<ScheduleRepository>();
    }
    final repository = _instance ??= ScheduleRepository();
    Get.put<ScheduleRepository>(repository, permanent: true);
    return repository;
  }

  ScheduleApi get _scheduleApi =>
      _scheduleApiOverride ?? Get.find<ScheduleApi>();
  BlackoutApi get _blackoutApi =>
      _blackoutApiOverride ?? Get.find<BlackoutApi>();

  bool get _remote => _scheduleApi is RemoteApi;

  static const String _kSchedules = 'sg_schedules';
  static const String _kBlackouts = 'sg_blackouts';

  final List<RegularSchedule> _schedules = [];
  final List<BlackoutPeriod> _blackouts = [];
  final Set<String> _deletedScheduleIds = {};
  final Map<String, RegularSchedule> _touchedSchedules = {};
  final Set<String> _deletedBlackoutIds = {};
  final Map<String, BlackoutPeriod> _touchedBlackouts = {};
  final List<void Function(ScheduleChange)> _watchers = [];

  /// Bumped on every confirmed class change so stale server lists merge.
  int revision = 0;

  /// Bumped on every confirmed closure change so stale server lists merge.
  int blackoutRevision = 0;

  bool _schedulesFailed = false;
  bool _blackoutsFailed = false;

  bool get schedulesFailed => _schedulesFailed;
  bool get blackoutsFailed => _blackoutsFailed;

  List<RegularSchedule> get schedules => List.unmodifiable(_schedules);
  List<BlackoutPeriod> get blackouts => List.unmodifiable(_blackouts);

  List<RegularSchedule> getSchedulesByRoomId(String roomId) =>
      _schedules.where((s) => s.roomId == roomId).toList();

  List<BlackoutPeriod> getBlackoutsForRoom(String roomId) => _blackouts
      .where((bo) => bo.appliesToAllRooms || bo.roomId == roomId)
      .toList();

  void watch(void Function(ScheduleChange) watcher) => _watchers.add(watcher);
  void unwatch(void Function(ScheduleChange) watcher) =>
      _watchers.remove(watcher);

  void _publish(ScheduleChange change) {
    for (final watcher in List.of(_watchers)) {
      watcher(change);
    }
  }

  @override
  void onClose() {
    _roomRepository.unwatch(_onRoomChange);
    super.onClose();
  }

  // ==========================================
  // PERSISTENCE
  // ==========================================

  static List<T>? _decodeList<T>(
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

  /// Loads the local cache written by [load].
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _schedules
        ..clear()
        ..addAll(
          _decodeList(prefs.getString(_kSchedules), RegularSchedule.fromJson) ??
              [],
        );
      _blackouts
        ..clear()
        ..addAll(
          _decodeList(prefs.getString(_kBlackouts), BlackoutPeriod.fromJson) ??
              [],
        );
    } catch (_) {}
    update();
  }

  /// Drops cached rows and the persisted keys (session end).
  Future<void> clear() async {
    _schedules.clear();
    _blackouts.clear();
    _deletedScheduleIds.clear();
    _touchedSchedules.clear();
    _deletedBlackoutIds.clear();
    _touchedBlackouts.clear();
    _schedulesFailed = false;
    _blackoutsFailed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kSchedules);
      await prefs.remove(_kBlackouts);
    } catch (_) {}
    update();
  }

  /// Clears memory without touching SharedPreferences (tests).
  void clearForTest() {
    _schedules.clear();
    _blackouts.clear();
    _deletedScheduleIds.clear();
    _touchedSchedules.clear();
    _deletedBlackoutIds.clear();
    _touchedBlackouts.clear();
    _schedulesFailed = false;
    _blackoutsFailed = false;
    update();
  }

  /// Writes both collections, guarded by the session generation.
  Future<void> _persist({int? session}) async {
    final origin = session ?? SessionRepository.generation;
    final schedules = jsonEncode(_schedules.map((s) => s.toJson()).toList());
    final blackouts = jsonEncode(_blackouts.map((bo) => bo.toJson()).toList());
    try {
      final p = await SharedPreferences.getInstance();
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kSchedules, schedules);
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kBlackouts, blackouts);
    } catch (_) {
      // Penyimpanan lokal tidak tersedia - lewati.
    }
  }

  void _save() {
    unawaited(_persist(session: SessionRepository.generation));
  }

  // ==========================================
  // READS
  // ==========================================

  /// Reloads classes only. Returns true when the server list was adopted;
  /// false keeps the cache and marks the read failed for retry.
  Future<bool> refreshSchedules() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return false;
    final session = SessionRepository.generation;
    final since = revision;
    try {
      final list = await _scheduleApi.getSchedules();
      if (!SessionRepository.isCurrent(session)) return false;
      replaceSchedulesFromServer(list, since: since);
      _schedulesFailed = false;
      await _persist(session: session);
      return true;
    } catch (_) {
      if (SessionRepository.isCurrent(session)) {
        _schedulesFailed = true;
        update();
      }
      return false;
    }
  }

  /// Reloads closures only, independent of [refreshSchedules].
  Future<bool> refreshBlackouts() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return false;
    final session = SessionRepository.generation;
    final since = blackoutRevision;
    try {
      final list = await _blackoutApi.getBlackouts();
      if (!SessionRepository.isCurrent(session)) return false;
      replaceBlackoutsFromServer(list, since: since);
      _blackoutsFailed = false;
      await _persist(session: session);
      return true;
    } catch (_) {
      if (SessionRepository.isCurrent(session)) {
        _blackoutsFailed = true;
        update();
      }
      return false;
    }
  }

  bool _hasRoom(String id) => _roomRepository.getRoomById(id) != null;

  RegularSchedule _withRoomLabel(RegularSchedule s) {
    final room = _roomRepository.getRoomById(s.roomId);
    if (room == null || room.name == s.roomName) return s;
    return s.copyWith(roomName: room.name);
  }

  BlackoutPeriod _withRoomLabelBlackout(BlackoutPeriod b) {
    if (b.appliesToAllRooms) return b;
    final room = _roomRepository.getRoomById(b.roomId!);
    if (room == null || room.name == b.roomName) return b;
    return b.copyWith(roomName: room.name);
  }

  /// Replaces the class cache with a server list captured at [since].
  ///
  /// When a confirmed change landed while the list was in flight, local
  /// deletions and touched rows win and rows for rooms that are now gone are
  /// dropped, so an older list never resurrects orphans or old labels.
  void replaceSchedulesFromServer(
    List<RegularSchedule> list, {
    required int since,
  }) {
    if (revision == since) {
      _schedules
        ..clear()
        ..addAll(list);
    } else {
      final merged = <RegularSchedule>[];
      for (final s in list) {
        if (_deletedScheduleIds.contains(s.id)) continue;
        final local = _touchedSchedules[s.id];
        if (local != null) {
          merged.add(local);
          continue;
        }
        if (s.roomId.isNotEmpty && !_hasRoom(s.roomId)) continue;
        merged.add(_withRoomLabel(s));
      }
      for (final local in _touchedSchedules.values) {
        if (!merged.any((m) => m.id == local.id)) merged.add(local);
      }
      _schedules
        ..clear()
        ..addAll(merged);
    }
    _deletedScheduleIds.clear();
    _touchedSchedules.clear();
    update();
  }

  /// Same merge rules as [replaceSchedulesFromServer], for closures.
  void replaceBlackoutsFromServer(
    List<BlackoutPeriod> list, {
    required int since,
  }) {
    if (blackoutRevision == since) {
      _blackouts
        ..clear()
        ..addAll(list);
    } else {
      final merged = <BlackoutPeriod>[];
      for (final b in list) {
        if (_deletedBlackoutIds.contains(b.id)) continue;
        final local = _touchedBlackouts[b.id];
        if (local != null) {
          merged.add(local);
          continue;
        }
        if (!b.appliesToAllRooms && !_hasRoom(b.roomId!)) continue;
        merged.add(_withRoomLabelBlackout(b));
      }
      for (final local in _touchedBlackouts.values) {
        if (!merged.any((m) => m.id == local.id)) merged.add(local);
      }
      _blackouts
        ..clear()
        ..addAll(merged);
    }
    _deletedBlackoutIds.clear();
    _touchedBlackouts.clear();
    update();
  }

  // ==========================================
  // ROOM CHANGE RECONCILIATION
  // ==========================================

  /// Deleted rooms drop their classes and room-specific closures (global
  /// closures stay); renamed rooms update the labels on their rows.
  void _onRoomChange(RoomChange change) {
    final deletedId = change.deletedId;
    if (deletedId != null) {
      final removedSchedules = _schedules.any((s) => s.roomId == deletedId);
      final removedBlackouts = _blackouts.any((b) => b.roomId == deletedId);
      if (!removedSchedules && !removedBlackouts) return;
      _schedules.removeWhere((s) => s.roomId == deletedId);
      _blackouts.removeWhere((b) => b.roomId == deletedId);
      _touchedSchedules.removeWhere((_, s) => s.roomId == deletedId);
      _touchedBlackouts.removeWhere((_, b) => b.roomId == deletedId);
      _deletedScheduleIds.removeWhere(
        (id) => _schedules.every((s) => s.id != id),
      );
      revision++;
      blackoutRevision++;
      _publish(ScheduleChange(roomId: deletedId));
      _save();
      update();
      return;
    }
    final room = change.changed;
    if (room == null) return;
    var changed = false;
    for (var i = 0; i < _schedules.length; i++) {
      final s = _schedules[i];
      if (s.roomId == room.id && s.roomName != room.name) {
        _schedules[i] = s.copyWith(roomName: room.name);
        _touchedSchedules[s.id] = _schedules[i];
        changed = true;
      }
    }
    for (var i = 0; i < _blackouts.length; i++) {
      final b = _blackouts[i];
      if (b.roomId == room.id && b.roomName != room.name) {
        _blackouts[i] = b.copyWith(roomName: room.name);
        _touchedBlackouts[b.id] = _blackouts[i];
        changed = true;
      }
    }
    if (!changed) return;
    revision++;
    blackoutRevision++;
    _publish(ScheduleChange(roomId: room.id));
    _save();
    update();
  }

  static bool _isWriteRefusal(ApiException error) =>
      error.kind == ApiErrorKind.conflict ||
      error.kind == ApiErrorKind.validation ||
      error.kind == ApiErrorKind.authentication ||
      error.kind == ApiErrorKind.forbidden;

  // ==========================================
  // CLASS WRITES
  // ==========================================

  /// Menambah jadwal kuliah reguler baru setelah server mengonfirmasi.
  ///
  /// The draft is ID-free: the server assigns the ID and room label. A refused
  /// save rethrows without inventing a row; a lost response rereads the list
  /// and adopts an exact match once.
  Future<void> addRegularSchedule(RegularSchedule schedule) async {
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      return addRegularScheduleInput(ClassInput.fromSchedule(schedule));
    }
    _schedules.add(schedule);
    _touchedSchedules[schedule.id] = schedule;
    _publish(
      ScheduleChange(roomId: schedule.roomId, dayOfWeek: schedule.dayOfWeek),
    );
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
      final room = _roomRepository.getRoomById(input.roomId);
      if (room == null) {
        throw ApiException(
          'Room ${input.roomId} is not in the catalog',
          kind: ApiErrorKind.validation,
        );
      }
      final created = RegularSchedule(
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
      );
      _schedules.add(created);
      _touchedSchedules[created.id] = created;
      revision++;
      _publish(
        ScheduleChange(roomId: created.roomId, dayOfWeek: created.dayOfWeek),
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
    _schedules.add(created);
    _touchedSchedules[created.id] = created;
    revision++;
    _publish(
      ScheduleChange(roomId: created.roomId, dayOfWeek: created.dayOfWeek),
    );
    update();
    _save();
  }

  /// Memperbarui jadwal kuliah reguler setelah server mengonfirmasi.
  Future<void> updateRegularSchedule(RegularSchedule schedule) async {
    final index = _schedules.indexWhere((s) => s.id == schedule.id);
    if (index == -1) return;
    final previous = _schedules[index];
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _schedules[index] = schedule;
      _touchedSchedules[schedule.id] = schedule;
      revision++;
      _publish(
        ScheduleChange(roomId: previous.roomId, dayOfWeek: previous.dayOfWeek),
      );
      _publish(
        ScheduleChange(roomId: schedule.roomId, dayOfWeek: schedule.dayOfWeek),
      );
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
    final idx = _schedules.indexWhere((s) => s.id == saved!.id);
    if (idx == -1) return;
    _schedules[idx] = saved;
    _touchedSchedules[saved.id] = saved;
    revision++;
    _publish(
      ScheduleChange(roomId: previous.roomId, dayOfWeek: previous.dayOfWeek),
    );
    _publish(ScheduleChange(roomId: saved.roomId, dayOfWeek: saved.dayOfWeek));
    update();
    _save();
  }

  /// Menghapus jadwal kuliah reguler setelah server mengonfirmasi.
  Future<void> deleteRegularSchedule(String scheduleId) async {
    final index = _schedules.indexWhere((s) => s.id == scheduleId);
    if (index == -1) return;
    final previous = _schedules[index];
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _schedules.removeAt(index);
      _deletedScheduleIds.add(scheduleId);
      revision++;
      _publish(
        ScheduleChange(roomId: previous.roomId, dayOfWeek: previous.dayOfWeek),
      );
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
    _schedules.removeWhere((s) => s.id == scheduleId);
    _deletedScheduleIds.add(scheduleId);
    revision++;
    _publish(
      ScheduleChange(roomId: previous.roomId, dayOfWeek: previous.dayOfWeek),
    );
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
    final index = _schedules.indexWhere((s) => s.id == scheduleId);
    if (index == -1) return;
    final current = _schedules[index];
    final desired = isActive ?? !current.isActive;
    if (current.isActive == desired) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      final updated = current.copyWith(isActive: desired);
      _schedules[index] = updated;
      _touchedSchedules[scheduleId] = updated;
      revision++;
      _publish(
        ScheduleChange(roomId: updated.roomId, dayOfWeek: updated.dayOfWeek),
      );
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
    final idx = _schedules.indexWhere((s) => s.id == scheduleId);
    if (idx == -1) return;
    _schedules[idx] = saved;
    _touchedSchedules[saved.id] = saved;
    revision++;
    _publish(ScheduleChange(roomId: saved.roomId, dayOfWeek: saved.dayOfWeek));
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
  // CLOSURE WRITES
  // ==========================================

  /// Menambah periode blackout baru setelah server mengonfirmasi.
  Future<void> addBlackoutPeriod(BlackoutPeriod period) async {
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
      return addBlackoutInput(ClosureInput.fromPeriod(period));
    }
    _blackouts.add(period);
    _touchedBlackouts[period.id] = period;
    _publish(_closureChange(period));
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
        final room = _roomRepository.getRoomById(input.roomId!);
        if (room == null) {
          throw ApiException(
            'Room ${input.roomId} is not in the catalog',
            kind: ApiErrorKind.validation,
          );
        }
        roomName = room.name;
      }
      final created = BlackoutPeriod(
        id: 'bo-${DateTime.now().microsecondsSinceEpoch}',
        roomId: input.appliesToAllRooms ? null : input.roomId,
        roomName: roomName,
        title: input.title,
        reason: input.reason,
        startDate: start,
        endDate: end,
        isActive: input.isActive,
        createdBy: input.createdBy,
      );
      _blackouts.add(created);
      _touchedBlackouts[created.id] = created;
      blackoutRevision++;
      _publish(_closureChange(created));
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
    _blackouts.add(created);
    _touchedBlackouts[created.id] = created;
    blackoutRevision++;
    _publish(_closureChange(created));
    update();
    _save();
  }

  /// Memperbarui periode blackout setelah server mengonfirmasi.
  Future<void> updateBlackoutPeriod(
    BlackoutPeriod period, {
    bool preserveScope = false,
  }) async {
    final index = _blackouts.indexWhere((b) => b.id == period.id);
    if (index == -1) return;
    final previous = _blackouts[index];
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _blackouts[index] = period;
      _touchedBlackouts[period.id] = period;
      blackoutRevision++;
      _publish(_closureChange(previous));
      _publish(_closureChange(period));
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
    final idx = _blackouts.indexWhere((b) => b.id == saved!.id);
    if (idx == -1) return;
    _blackouts[idx] = saved;
    _touchedBlackouts[saved.id] = saved;
    blackoutRevision++;
    _publish(_closureChange(previous));
    _publish(_closureChange(saved));
    update();
    _save();
  }

  /// Menghapus periode blackout setelah server mengonfirmasi.
  Future<void> deleteBlackoutPeriod(String periodId) async {
    final index = _blackouts.indexWhere((b) => b.id == periodId);
    if (index == -1) return;
    final previous = _blackouts[index];
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _blackouts.removeAt(index);
      _deletedBlackoutIds.add(periodId);
      blackoutRevision++;
      _publish(_closureChange(previous));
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
    _blackouts.removeWhere((b) => b.id == periodId);
    _deletedBlackoutIds.add(periodId);
    blackoutRevision++;
    _publish(_closureChange(previous));
    update();
    _save();
  }

  /// Mengubah status aktif/nonaktif periode blackout setelah konfirmasi.
  Future<void> toggleBlackoutStatus(String periodId, {bool? isActive}) async {
    final index = _blackouts.indexWhere((b) => b.id == periodId);
    if (index == -1) return;
    final current = _blackouts[index];
    final desired = isActive ?? !current.isActive;
    if (current.isActive == desired) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      final updated = current.copyWith(isActive: desired);
      _blackouts[index] = updated;
      _touchedBlackouts[periodId] = updated;
      blackoutRevision++;
      _publish(_closureChange(updated));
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
    final idx = _blackouts.indexWhere((b) => b.id == periodId);
    if (idx == -1) return;
    _blackouts[idx] = saved;
    _touchedBlackouts[saved.id] = saved;
    blackoutRevision++;
    _publish(_closureChange(saved));
    update();
    _save();
  }

  static ScheduleChange _closureChange(BlackoutPeriod b) => ScheduleChange(
    roomId: b.appliesToAllRooms ? null : b.roomId,
    startDate: b.startDate,
    endDate: b.endDate,
  );

  static bool _sameClosureFields(BlackoutPeriod a, BlackoutPeriod b) =>
      a.roomId == b.roomId &&
      a.title == b.title &&
      a.reason == b.reason &&
      CampusTime.formatCivil(a.startDate) ==
          CampusTime.formatCivil(b.startDate) &&
      CampusTime.formatCivil(a.endDate) == CampusTime.formatCivil(b.endDate) &&
      a.isActive == b.isActive &&
      a.createdBy == b.createdBy;
}
