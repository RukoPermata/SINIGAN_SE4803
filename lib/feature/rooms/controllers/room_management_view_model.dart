import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../data/models/room.dart';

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
class RoomManagementViewModel extends GetxController with ReactiveRevision {
  RoomManagementViewModel(this._repository);

  final RoomManagementRepository _repository;
  late final VoidCallback _unsubscribe;

  static const String allOption = 'All';

  final TextEditingController searchController = TextEditingController();

  final RxString _searchQuery = ''.obs;
  final RxString _statusFilter = allOption.obs;
  final RxString _buildingFilter = allOption.obs;

  /// Rooms whose activity toggle is awaiting confirmation.
  final RxSet<String> pendingToggles = <String>{}.obs;

  /// Rooms whose delete is awaiting confirmation.
  final RxSet<String> pendingDeletes = <String>{}.obs;

  String get searchQuery => _searchQuery.value;
  String get statusFilter => _statusFilter.value;
  String get buildingFilter => _buildingFilter.value;

  List<Room> get rooms => _repository.rooms;
  int get totalRooms => rooms.length;
  int get activeRooms => rooms.where((room) => room.isActive).length;
  int get inactiveRooms => totalRooms - activeRooms;

  /// Building names for the filter dropdown; "All" first.
  List<String> get buildings =>
      {allOption, ...rooms.map((room) => room.building)}.toList();

  /// Rooms matching the current search text and filters.
  List<Room> get filteredRooms {
    final query = _searchQuery.value.toLowerCase();
    return rooms.where((room) {
      if (_statusFilter.value == 'Active' && !room.isActive) return false;
      if (_statusFilter.value == 'Inactive' && room.isActive) return false;
      if (_buildingFilter.value != allOption &&
          room.building != _buildingFilter.value) {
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
      _searchQuery.value.isNotEmpty ||
      _statusFilter.value != allOption ||
      _buildingFilter.value != allOption;

  void setSearchQuery(String value) {
    final next = value.trim();
    if (next == _searchQuery.value) return;
    _searchQuery.value = next;
  }

  void clearSearchQuery() {
    searchController.clear();
    if (_searchQuery.value.isEmpty) return;
    _searchQuery.value = '';
  }

  void setStatusFilter(String status) {
    if (_statusFilter.value == status) return;
    _statusFilter.value = status;
  }

  void setBuildingFilter(String building) {
    if (_buildingFilter.value == building) return;
    _buildingFilter.value = building;
  }

  /// Clears the search box and every filter.
  void resetFilters() {
    searchController.clear();
    _searchQuery.value = '';
    _statusFilter.value = allOption;
    _buildingFilter.value = allOption;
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
