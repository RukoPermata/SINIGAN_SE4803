import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../data/repositories/room_repository.dart';
import '../../../data/repositories/schedule_repository.dart';
import '../data/models/availability.dart';
import '../data/models/room.dart';
import '../../schedules/data/models/regular_schedule.dart';
import '../controllers/room_calendar_controller.dart';
import '../controllers/room_catalog_controller.dart';
import '../controllers/room_detail_view_model.dart';
import '../controllers/room_management_view_model.dart';

/// Registers the room ViewModels in the GetX container.
///
/// The shared catalog controller is a singleton; the detail, calendar and
/// management controllers are route-local and disposed when their route pops.
class RoomBinding {
  const RoomBinding._();

  static RoomRepository register() => RoomRepository.instance;

  /// Registers the catalog controller once (the Explore tab keeps it alive).
  static RoomCatalogController registerCatalog() {
    if (Get.isRegistered<RoomCatalogController>()) {
      return Get.find<RoomCatalogController>();
    }
    final controller = RoomCatalogController(register());
    Get.put<RoomCatalogController>(controller, permanent: true);
    return controller;
  }

  /// Route-local management controller for the admin screen.
  static RoomManagementViewModel registerManagement() {
    if (Get.isRegistered<RoomManagementViewModel>()) {
      return Get.find<RoomManagementViewModel>();
    }
    final controller = RoomManagementViewModel(
      _ManagementRepository(register()),
    );
    Get.put<RoomManagementViewModel>(controller);
    return controller;
  }

  /// Route-local detail controller: resolves the room and today's classes by
  /// ID from the confirmed repositories, never from a passed snapshot.
  static RoomDetailViewModel registerDetail({required String roomId}) {
    final controller = RoomDetailViewModel(
      roomId: roomId,
      repository: _DetailRepository(register(), ScheduleRepository.instance),
    );
    Get.put<RoomDetailViewModel>(controller);
    return controller;
  }

  /// Route-local calendar controller reading confirmed server occupancy.
  static RoomCalendarController registerCalendar({required String roomId}) {
    final controller = RoomCalendarController(
      roomId: roomId,
      repository: _OccupancyAdapter(),
    );
    Get.put<RoomCalendarController>(controller);
    return controller;
  }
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
  bool get roomsConfirmed => _rooms.roomsConfirmed;

  @override
  bool get roomsFailed => _rooms.roomsFailed;

  @override
  bool get isSyncing => _rooms.isSyncing;

  @override
  VoidCallback listen(VoidCallback listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  @override
  Future<void> retry() => _rooms.retry();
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

  // Deleting a room cascades to the classes and room-specific closures the
  // schedule owner holds, because it subscribes to the room change feed.
  @override
  Future<void> deleteRoom(String id) => _rooms.deleteRoom(id);
}
