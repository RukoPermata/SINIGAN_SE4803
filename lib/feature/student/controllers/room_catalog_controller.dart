import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../shared/data/mock_data_store.dart';
import '../../shared/data/models/room.dart';

/// ViewModel for the student Room Catalog (FR-03).
///
/// Holds search text, floor and capacity filters and derives the visible room
/// list. The screen only renders what this exposes.
class RoomCatalogController extends GetxController {
  RoomCatalogController({MockDataStore? store})
    : _store = store ?? MockDataStore.instance;

  final MockDataStore _store;

  static const Map<String, int> capacityOptions = {
    'Any size': 0,
    '≥ 20 people': 20,
    '≥ 40 people': 40,
    '≥ 60 people': 60,
  };

  final TextEditingController searchController = TextEditingController();

  String _query = '';
  int? _floor;
  int _minCapacity = 0;

  String get query => _query;
  int? get floor => _floor;
  int get minCapacity => _minCapacity;

  /// Floors that appear in the catalog, ascending.
  List<int> get floors {
    final values = _store.rooms.map((room) => room.floor).toSet().toList()
      ..sort();
    return values;
  }

  /// Rooms matching every active filter; active rooms first, then by name.
  List<Room> get rooms {
    final q = _query.toLowerCase();
    final filtered =
        _store.rooms.where((room) {
          if (_floor != null && room.floor != _floor) return false;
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
    update();
  }

  @override
  void onClose() {
    searchController.dispose();
    super.onClose();
  }
}
