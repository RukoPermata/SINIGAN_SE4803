import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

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
class RoomCatalogController extends GetxController with ReactiveRevision {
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

  final RxString _query = ''.obs;
  final RxnInt _floor = RxnInt();
  final RxInt _minCapacity = 0.obs;
  final RxString _statusFilter = 'All'.obs;

  String get query => _query.value;
  int? get floor => _floor.value;
  int get minCapacity => _minCapacity.value;
  String get statusFilter => _statusFilter.value;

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
    final q = _query.value.toLowerCase();
    final filtered =
        _store.rooms.where((room) {
          if (_floor.value != null && room.floor != _floor.value) return false;
          if (_statusFilter.value == 'Active' && !room.isActive) return false;
          if (_statusFilter.value == 'Inactive' && room.isActive) return false;
          if (room.capacity < _minCapacity.value) return false;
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
      _query.value.isNotEmpty ||
      _floor.value != null ||
      _minCapacity.value > 0 ||
      _statusFilter.value != 'All';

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
    if (next == _query.value) return;
    _query.value = next;
  }

  void clearQuery() {
    searchController.clear();
    if (_query.value.isEmpty) return;
    _query.value = '';
  }

  void setFloor(int? value) {
    if (_floor.value == value) return;
    _floor.value = value;
  }

  void setStatusFilter(String value) {
    if (_statusFilter.value == value) return;
    _statusFilter.value = value;
  }

  void setMinCapacity(int value) {
    if (_minCapacity.value == value) return;
    _minCapacity.value = value;
  }

  /// Clears the search box and every filter.
  void resetFilters() {
    searchController.clear();
    _query.value = '';
    _floor.value = null;
    _minCapacity.value = 0;
    _statusFilter.value = 'All';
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
