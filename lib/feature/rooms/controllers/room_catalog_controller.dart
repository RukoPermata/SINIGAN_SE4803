import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../data/models/room.dart';

/// Confirmed room catalog plus the load state the catalog needs to render.
abstract interface class RoomCatalogRepository {
  List<Room> get rooms;
  bool get roomsConfirmed;
  bool get roomsFailed;
  bool get isSyncing;
  VoidCallback listen(VoidCallback listener);
  Future<void> retry();
}

/// What the catalog should show right now.
enum RoomCatalogState {
  /// First read in flight and nothing confirmed yet.
  loading,

  /// Confirmed rooms matching the filters.
  ready,

  /// Confirmed empty catalog (no rooms exist at all).
  empty,

  /// Unconfirmed cache: rooms may be old until a read succeeds.
  stale,

  /// Read failed and nothing was confirmed yet.
  failed,

  /// Confirmed rooms exist, but no room matches the active filters.
  noMatches,
}

/// ViewModel for the student Room Catalog (FR-03).
///
/// Holds search, floor, status and capacity filters and derives the visible
/// room list and the catalog state. The screen only renders what this exposes.
class RoomCatalogController extends GetxController {
  RoomCatalogController(this._store);

  final RoomCatalogRepository _store;

  static const Map<String, int> capacityOptions = {
    'Any size': 0,
    '≥ 20 people': 20,
    '≥ 40 people': 40,
    '≥ 60 people': 60,
  };

  static const List<String> statusOptions = ['All', 'Active', 'Inactive'];

  final TextEditingController searchController = TextEditingController();

  String _query = '';
  int? _floor;
  int _minCapacity = 0;
  String _statusFilter = 'All';

  String get query => _query;
  int? get floor => _floor;
  int get minCapacity => _minCapacity;
  String get statusFilter => _statusFilter;

  /// Floors that appear in the catalog, ascending.
  List<int> get floors {
    final values = _store.rooms.map((room) => room.floor).toSet().toList()
      ..sort();
    return values;
  }

  /// All confirmed rooms before filtering.
  List<Room> get allRooms => _store.rooms;

  /// Rooms matching every active filter; active rooms first, then by name.
  List<Room> get rooms {
    final q = _query.toLowerCase();
    final filtered =
        _store.rooms.where((room) {
          if (_floor != null && room.floor != _floor) return false;
          if (_statusFilter == 'Active' && !room.isActive) return false;
          if (_statusFilter == 'Inactive' && room.isActive) return false;
          if (room.capacity < _minCapacity) return false;
          if (q.isEmpty) return true;
          return room.name.toLowerCase().contains(q) ||
              room.building.toLowerCase().contains(q) ||
              room.facilities.any(
                (facility) => facility.toLowerCase().contains(q),
              );
        }).toList()..sort((a, b) {
          if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
          return a.name.compareTo(b.name);
        });
    return filtered;
  }

  bool get isEmpty => rooms.isEmpty;

  bool get hasActiveFilters =>
      _query.isNotEmpty ||
      _floor != null ||
      _minCapacity > 0 ||
      _statusFilter != 'All';

  /// Current catalog state, distinguishing loading, empty, stale, failed,
  /// ready and no matches.
  RoomCatalogState get state {
    final hasRooms = _store.rooms.isNotEmpty;
    final confirmed = _store.roomsConfirmed;
    final failed = _store.roomsFailed;
    if (!hasRooms) {
      if (_store.isSyncing) return RoomCatalogState.loading;
      if (failed) return RoomCatalogState.failed;
      if (!confirmed) return RoomCatalogState.stale;
      return RoomCatalogState.empty;
    }
    if (!confirmed) return RoomCatalogState.stale;
    return rooms.isEmpty ? RoomCatalogState.noMatches : RoomCatalogState.ready;
  }

  /// True when a refresh failed after data was already confirmed; the list
  /// stays visible and retry is offered.
  bool get refreshFailed => _store.roomsFailed && _store.roomsConfirmed;

  /// Retries only the failed reads (or a full sync when none are marked).
  Future<void> retry() => _store.retry();

  void setQuery(String value) {
    final next = value.trim();
    if (next == _query) return;
    _query = next;
    update();
  }

  void clearQuery() {
    searchController.clear();
    if (_query.isEmpty) return;
    _query = '';
    update();
  }

  void setFloor(int? value) {
    if (_floor == value) return;
    _floor = value;
    update();
  }

  void setStatusFilter(String value) {
    if (_statusFilter == value) return;
    _statusFilter = value;
    update();
  }

  void setMinCapacity(int value) {
    if (_minCapacity == value) return;
    _minCapacity = value;
    update();
  }

  /// Clears the search box and every filter.
  void resetFilters() {
    searchController.clear();
    _query = '';
    _floor = null;
    _minCapacity = 0;
    _statusFilter = 'All';
    update();
  }

  VoidCallback? _unsubscribe;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = _store.listen(update);
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    searchController.dispose();
    super.onClose();
  }
}
