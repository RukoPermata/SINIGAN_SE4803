import 'package:flutter/foundation.dart';

import '../../../data/mock_data_store.dart';
import '../data/models/room.dart';
import '../../../data/repositories/room_repository.dart';
import '../controllers/room_catalog_controller.dart';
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
