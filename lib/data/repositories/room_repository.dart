import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../config/network/api_transport.dart';
import '../../core/helper/date_time_utils.dart';
import '../../feature/rooms/data/models/availability.dart';
import '../../feature/rooms/data/models/room.dart';
import '../services/availability_service.dart';
import '../services/room_service.dart';
import 'session_repository.dart';

/// Event published after a confirmed room mutation.
class RoomChange {
  const RoomChange({this.deletedId, this.changed});

  /// Set when a room was confirmed deleted.
  final String? deletedId;

  /// Set when a room was confirmed created, edited or toggled.
  final Room? changed;
}

/// Single owner of the room cache and every room write.
///
/// Dependent owners (e.g. schedule filters) subscribe with [watch] to reconcile
/// when a room is deleted or changed.
class RoomRepository extends GetxController {
  RoomRepository({RoomApi? api}) : _apiOverride = api;

  final RoomApi? _apiOverride;

  static RoomRepository? _instance;

  static RoomRepository get instance {
    if (Get.isRegistered<RoomRepository>()) {
      return Get.find<RoomRepository>();
    }
    final repository = _instance ??= RoomRepository();
    Get.put<RoomRepository>(repository, permanent: true);
    return repository;
  }

  final List<Room> _rooms = [];
  final List<void Function(RoomChange)> _watchers = [];
  final Set<String> _deletedIds = {};
  final Map<String, Room> _touched = {};

  /// Called after every confirmed mutation so the store can persist the cache.
  VoidCallback? onRoomsChanged;

  /// Bumped on every confirmed mutation so stale server lists can be merged.
  int revision = 0;

  RoomApi get _api => _apiOverride ?? Get.find<RoomApi>();

  /// True on the network adapter; fakes run fully offline.
  bool get _remote => _api is RemoteApi;

  List<Room> get rooms => List.unmodifiable(_rooms);

  int get activeCount => _rooms.where((r) => r.isActive).length;

  Room? getRoomById(String id) {
    try {
      return _rooms.firstWhere((r) => r.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Subscribes a dependent owner to room changes.
  void watch(void Function(RoomChange) watcher) => _watchers.add(watcher);

  void unwatch(void Function(RoomChange) watcher) => _watchers.remove(watcher);

  /// Replaces the cache from local disk or a test seed (no event published).
  void setAll(List<Room> rooms) {
    _rooms
      ..clear()
      ..addAll(rooms);
    _deletedIds.clear();
    _touched.clear();
    update();
  }

  /// Clears the cache on session end without publishing events.
  void reset() {
    _rooms.clear();
    _deletedIds.clear();
    _touched.clear();
    update();
  }

  /// Replaces the cache with a server list captured at [since].
  ///
  /// If a confirmed mutation landed while the list was in flight, local
  /// deletions and touched rooms win so an older list never resurrects a
  /// deleted room or drops a confirmed change.
  void replaceFromServer(List<Room> rooms, {required int since}) {
    if (revision == since) {
      _rooms
        ..clear()
        ..addAll(rooms);
    } else {
      final merged = <Room>[];
      for (final room in rooms) {
        if (_deletedIds.contains(room.id)) continue;
        merged.add(_touched[room.id] ?? room);
      }
      for (final room in _touched.values) {
        if (!merged.any((m) => m.id == room.id)) merged.add(room);
      }
      _rooms
        ..clear()
        ..addAll(merged);
    }
    _deletedIds.clear();
    _touched.clear();
    update();
  }

  void _publish(RoomChange change) {
    revision++;
    update();
    onRoomsChanged?.call();
    for (final watcher in List.of(_watchers)) {
      watcher(change);
    }
  }

  /// Menambah ruangan baru setelah server mengonfirmasi (ID dari server).
  ///
  /// A refused create (validation/conflict/auth) rethrows and invents no row.
  /// A lost response rereads the room list and adopts the created room once,
  /// otherwise rethrows so the form can keep the input for retry.
  Future<void> addRoom(Room room) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _rooms.add(room);
      _touched[room.id] = room;
      _publish(RoomChange(changed: room));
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
    _touched[created.id] = created;
    _publish(RoomChange(changed: created));
  }

  /// Memperbarui ruangan setelah server mengonfirmasi.
  ///
  /// A refused edit rethrows and keeps the old row. A lost response rereads
  /// the list: only an exact match of the requested fields is adopted, never
  /// a blind resend.
  Future<void> updateRoom(Room room) async {
    final index = _rooms.indexWhere((r) => r.id == room.id);
    if (index == -1) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _rooms[index] = room;
      _touched[room.id] = room;
      _publish(RoomChange(changed: room));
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
    _touched[saved.id] = saved;
    _publish(RoomChange(changed: saved));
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
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      final updated = current.copyWith(isActive: desired);
      _rooms[index] = updated;
      _touched[roomId] = updated;
      _publish(RoomChange(changed: updated));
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
    _touched[roomId] = saved;
    _publish(RoomChange(changed: saved));
  }

  /// Menghapus ruangan dari master data setelah server mengonfirmasi.
  ///
  /// A refused deletion (e.g. 409 conflict) rethrows and keeps local rows. A
  /// lost response rereads the room list to confirm absence before dropping
  /// the room; cascaded classes and room closures are owned by the store.
  Future<void> deleteRoom(String roomId) async {
    if (SessionRepository.instance.isAuthenticatedWithServer && _remote) {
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
    _deletedIds.add(roomId);
    _touched.remove(roomId);
    _publish(RoomChange(deletedId: roomId));
  }

  // ==========================================
  // OCCUPANCY PROJECTION (read-only, per session)
  // ==========================================

  AvailabilityApi get _availabilityApi => Get.isRegistered<AvailabilityApi>()
      ? Get.find<AvailabilityApi>()
      : const ApiClientAvailabilityApi();

  /// Session generation the cached projections belong to; a session change
  /// drops every entry so another account never sees a previous projection.
  int _occupancySession = -1;

  final Map<String, RoomAvailability> _occupancy = {};
  final Map<String, int> _occupancyRequestSeq = {};
  final Set<String> _occupancyFailed = {};
  int _occupancySeq = 0;

  /// Cache key: session, room and WIB civil day.
  String _occupancyKey(String roomId, String date) => '$roomId|$date';

  void _syncOccupancySession() {
    final session = SessionRepository.generation;
    if (_occupancySession == session) return;
    _occupancySession = session;
    _occupancy.clear();
    _occupancyFailed.clear();
    _occupancyRequestSeq.clear();
  }

  /// Drops every cached projection; used on session end and tests.
  void clearOccupancy() {
    _occupancy.clear();
    _occupancyFailed.clear();
    _occupancyRequestSeq.clear();
    update();
  }

  /// Latest accepted projection for this room and civil date, if any.
  RoomAvailability? occupancyFor(String roomId, String date) {
    _syncOccupancySession();
    return _occupancy[_occupancyKey(roomId, date)];
  }

  /// True when the last read for this room/date failed and no newer one
  /// succeeded; the calendar must not enable slots while this is set.
  bool occupancyFailedFor(String roomId, String date) {
    _syncOccupancySession();
    return _occupancyFailed.contains(_occupancyKey(roomId, date));
  }

  /// Whether a read is currently in flight for this room/date.
  bool occupancyLoading(String roomId, String date) {
    _syncOccupancySession();
    return _occupancyInFlight.contains(_occupancyKey(roomId, date));
  }

  final Set<String> _occupancyInFlight = {};

  /// Reads the authoritative occupancy for one room and civil date.
  ///
  /// The request is keyed by session, room and WIB day. A reply that is
  /// superseded by a newer request for the same key, or by a session change,
  /// is rejected instead of overwriting newer state.
  Future<RoomAvailability?> refreshOccupancy(String roomId, String date) async {
    _syncOccupancySession();
    final key = _occupancyKey(roomId, date);
    final session = SessionRepository.generation;
    final seq = ++_occupancySeq;
    _occupancyRequestSeq[key] = seq;
    _occupancyInFlight.add(key);
    update();
    try {
      final result = await _availabilityApi.getAvailability(
        roomId: roomId,
        date: date,
      );
      if (!SessionRepository.isCurrent(session)) return null;
      if (_occupancyRequestSeq[key] != seq) return null;
      _occupancy[key] = result;
      _occupancyFailed.remove(key);
      return result;
    } catch (_) {
      if (!SessionRepository.isCurrent(session)) return null;
      if (_occupancyRequestSeq[key] != seq) return null;
      _occupancyFailed.add(key);
      return null;
    } finally {
      if (_occupancyRequestSeq[key] == seq) {
        _occupancyInFlight.remove(key);
        if (SessionRepository.isCurrent(session)) update();
      }
    }
  }

  /// Drops every projection that a confirmed room, class or closure change
  /// could invalidate. Called by the invalidation relay.
  void invalidateOccupancy({
    String? roomId,
    String? date,
    bool allRooms = false,
  }) {
    _syncOccupancySession();
    if (allRooms) {
      _occupancy.clear();
      _occupancyFailed.clear();
      _occupancyRequestSeq.clear();
      update();
      return;
    }
    final doomed = _occupancy.keys.where((key) {
      final parts = key.split('|');
      final keyRoom = parts[0];
      final keyDate = parts[1];
      if (roomId != null && keyRoom != roomId) return false;
      if (date != null && keyDate != date) return false;
      return true;
    }).toList();
    _dropOccupancyKeys(doomed);
  }

  /// Drops cached projections matching a class or closure change.
  ///
  /// A null [roomId] means the change covers every room (a global closure).
  /// Classes carry [dayOfWeek] and invalidate that weekday's cached dates;
  /// closures carry an inclusive civil [startDate]..[endDate] range. Both the
  /// previous and the new range are invalidated by calling this twice.
  void invalidateOccupancyRange({
    String? roomId,
    int? dayOfWeek,
    DateTime? startDate,
    DateTime? endDate,
    bool allRooms = false,
  }) {
    _syncOccupancySession();
    if (allRooms) {
      invalidateOccupancy(allRooms: true);
      return;
    }
    final from = startDate == null ? null : CampusTime.formatCivil(startDate);
    final to = endDate == null ? null : CampusTime.formatCivil(endDate);
    final doomed = _occupancy.entries
        .where((entry) {
          final parts = entry.key.split('|');
          final keyRoom = parts[0];
          final keyDate = parts[1];
          if (roomId != null && keyRoom != roomId) return false;
          if (dayOfWeek != null && entry.value.dayOfWeek != dayOfWeek) {
            return false;
          }
          if (from != null && keyDate.compareTo(from) < 0) return false;
          if (to != null && keyDate.compareTo(to) > 0) return false;
          return true;
        })
        .map((entry) => entry.key)
        .toList();
    _dropOccupancyKeys(doomed);
  }

  void _dropOccupancyKeys(List<String> keys) {
    if (keys.isEmpty) return;
    for (final key in keys) {
      _occupancy.remove(key);
      _occupancyFailed.remove(key);
      _occupancyRequestSeq.remove(key);
    }
    update();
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
}
