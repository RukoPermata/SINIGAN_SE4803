import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../shared/data/models/room.dart';

/// The room cache and confirmed writes used by management.
abstract interface class RoomManagementRepository {
  List<Room> get rooms;
  VoidCallback listen(VoidCallback listener);
  Future<void> addRoom(Room room);
  Future<void> updateRoom(Room room);
  Future<void> setRoomActive(String id, bool active);
  Future<void> deleteRoom(String id);
}

/// Owns room management filters and exposes confirmed repository state.
class RoomManagementViewModel extends GetxController {
  RoomManagementViewModel(this._repository);

  final RoomManagementRepository _repository;
  late final VoidCallback _unsubscribe;

  static const String allOption = 'All';

  final TextEditingController searchController = TextEditingController();

  String _searchQuery = '';
  String _statusFilter = allOption;
  String _buildingFilter = allOption;

  String get searchQuery => _searchQuery;
  String get statusFilter => _statusFilter;
  String get buildingFilter => _buildingFilter;

  List<Room> get rooms => _repository.rooms;
  int get totalRooms => rooms.length;
  int get activeRooms => rooms.where((room) => room.isActive).length;
  int get inactiveRooms => totalRooms - activeRooms;

  /// Building names for the filter dropdown; "All" first.
  List<String> get buildings =>
      {allOption, ...rooms.map((room) => room.building)}.toList();

  /// Rooms matching the current search text and filters.
  List<Room> get filteredRooms {
    final query = _searchQuery.toLowerCase();
    return rooms.where((room) {
      if (_statusFilter == 'Active' && !room.isActive) return false;
      if (_statusFilter == 'Inactive' && room.isActive) return false;
      if (_buildingFilter != allOption && room.building != _buildingFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      return room.name.toLowerCase().contains(query) ||
          room.building.toLowerCase().contains(query) ||
          room.locationNotes.toLowerCase().contains(query) ||
          room.facilities.any((f) => f.toLowerCase().contains(query));
    }).toList();
  }

  bool get hasActiveFilters =>
      _searchQuery.isNotEmpty ||
      _statusFilter != allOption ||
      _buildingFilter != allOption;

  void setSearchQuery(String value) {
    final next = value.trim();
    if (next == _searchQuery) return;
    _searchQuery = next;
    update();
  }

  void clearSearchQuery() {
    searchController.clear();
    if (_searchQuery.isEmpty) return;
    _searchQuery = '';
    update();
  }

  void setStatusFilter(String status) {
    if (_statusFilter == status) return;
    _statusFilter = status;
    update();
  }

  void setBuildingFilter(String building) {
    if (_buildingFilter == building) return;
    _buildingFilter = building;
    update();
  }

  /// Clears the search box and every filter.
  void resetFilters() {
    searchController.clear();
    _searchQuery = '';
    _statusFilter = allOption;
    _buildingFilter = allOption;
    update();
  }

  Future<void> addRoom(Room room) => _repository.addRoom(room);
  Future<void> updateRoom(Room room) => _repository.updateRoom(room);
  Future<void> setRoomActive(String id, bool active) =>
      _repository.setRoomActive(id, active);
  Future<void> deleteRoom(String id) => _repository.deleteRoom(id);

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = _repository.listen(update);
  }

  @override
  void onClose() {
    _unsubscribe();
    searchController.dispose();
    super.onClose();
  }
}
