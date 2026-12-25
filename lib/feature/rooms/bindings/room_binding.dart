import 'package:flutter/foundation.dart';

import '../../../data/mock_data_store.dart';
import '../../../data/repositories/schedule_repository.dart';
import '../data/models/availability.dart';
import '../data/models/room.dart';
import '../../../data/repositories/room_repository.dart';
import '../../schedules/data/models/regular_schedule.dart';
import '../controllers/room_calendar_controller.dart';
import '../controllers/room_catalog_controller.dart';
import '../controllers/room_detail_view_model.dart';
import '../controllers/room_management_view_model.dart';

/// Registers the shared room repository in the GetX container so every screen
/// and the store resolve the same cache instance.
class RoomBinding {
  const RoomBinding._();

  static RoomRepository register() => RoomRepository.instance;

  static RoomCatalogController catalogController() =>
      RoomCatalogController(MockDataStore.instance);

  static RoomManagementViewModel managementViewModel() =>
      RoomManagementViewModel(_ManagementRepository(register()));

  /// Route-local detail model: resolves the room and today's classes by ID
  /// from the confirmed repositories, never from a passed snapshot.
  static RoomDetailViewModel detailViewModel({required String roomId}) =>
      RoomDetailViewModel(
        roomId: roomId,
        repository: _DetailRepository(register(), ScheduleRepository.instance),
      );

  /// Route-local calendar model reading confirmed server occupancy.
  static RoomCalendarController calendarController({required String roomId}) =>
      RoomCalendarController(roomId: roomId, repository: _OccupancyAdapter());
}

/// Relays occupancy reads to [RoomRepository], which owns the cache.
class _OccupancyAdapter implements RoomOccupancyRepository {
  final RoomRepository _rooms = RoomBinding.register();

  @override
  RoomAvailability? occupancyFor(String roomId, String date) =>
      _rooms.occupancyFor(roomId, date);

  @override
  bool occupancyFailedFor(String roomId, String date) =>
      _rooms.occupancyFailedFor(roomId, date);

  @override
  bool occupancyLoading(String roomId, String date) =>
      _rooms.occupancyLoading(roomId, date);

  @override
  Future<RoomAvailability?> refreshOccupancy(String roomId, String date) =>
      _rooms.refreshOccupancy(roomId, date);

  @override
  VoidCallback listen(VoidCallback listener) {
    _rooms.addListener(listener);
    return () => _rooms.removeListener(listener);
  }
}

/// Composes the detail read from the room and schedule owners.
class _DetailRepository implements RoomDetailRepository {
  _DetailRepository(this._rooms, this._schedules) {
    _rooms.addListener(_notify);
    _schedules.addListener(_notify);
  }

  final RoomRepository _rooms;
  final ScheduleRepository _schedules;
  final List<VoidCallback> _listeners = [];

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  Room? getRoomById(String id) => _rooms.getRoomById(id);

  @override
  List<RegularSchedule> getSchedulesByRoomId(String roomId) =>
      _schedules.getSchedulesByRoomId(roomId);

  @override
  bool get roomsConfirmed => MockDataStore.instance.roomsConfirmed;

  @override
  bool get roomsFailed => MockDataStore.instance.roomsFailed;

  @override
  bool get isSyncing => MockDataStore.instance.isSyncing;

  @override
  VoidCallback listen(VoidCallback listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  @override
  Future<void> retry() => MockDataStore.instance.retry();
}

class _ManagementRepository implements RoomManagementRepository {
  _ManagementRepository(this._rooms);

  final RoomRepository _rooms;

  @override
  List<Room> get rooms => _rooms.rooms;

  @override
  VoidCallback listen(VoidCallback listener) => _rooms.addListener(listener);

  @override
  Future<void> addRoom(Room room) => _rooms.addRoom(room);

  @override
  Future<void> updateRoom(Room room) => _rooms.updateRoom(room);

  @override
  Future<void> setRoomActive(String id, bool active) =>
      _rooms.toggleRoomStatus(id, isActive: active);

  // The store delegates room deletion to the repository and cascades confirmed
  // removals to the classes and room-specific closures it owns.
  @override
  Future<void> deleteRoom(String id) => MockDataStore.instance.deleteRoom(id);
}
