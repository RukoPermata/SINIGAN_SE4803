import 'package:get/get.dart';

import '../../shared/data/mock_data_store.dart';
import '../../shared/data/models/room.dart';

/// ViewModel for the student Home tab.
///
/// Owns floor filtering and room selection state; the widget only renders what
/// [rooms] and [selectedFloor] say. Reads through [MockDataStore] until the
/// store is injected in a later task.
class StudentHomeTabController extends GetxController {
  StudentHomeTabController({MockDataStore? store})
    : _store = store ?? MockDataStore.instance;

  final MockDataStore _store;

  static const List<int?> _floorOptions = [null, 1, 2, 3, 7, 11];
  static const String _allFloorsLabel = 'All Floors';

  int? _selectedFloor;
  int? get selectedFloor => _selectedFloor;

  /// Floor chips: "All Floors" plus every offered floor.
  List<String> get floorLabels => [
    _allFloorsLabel,
    ..._floorOptions.whereType<int>().map((floor) => 'Floor $floor'),
  ];

  String get selectedFloorLabel =>
      _selectedFloor == null ? _allFloorsLabel : 'Floor $_selectedFloor';

  /// Active rooms on the selected floor, in store order.
  List<Room> get rooms => _store.rooms
      .where(
        (room) =>
            room.isActive &&
            (_selectedFloor == null || room.floor == _selectedFloor),
      )
      .toList(growable: false);

  bool get isEmpty => rooms.isEmpty;

  /// Applies the floor chip with [label]; unknown labels are ignored.
  void selectFloor(String label) {
    if (label == _allFloorsLabel) {
      _setFloor(null);
      return;
    }
    final match = RegExp(r'^Floor (\d+)$').firstMatch(label);
    if (match == null) return;
    final floor = int.tryParse(match.group(1)!);
    if (floor == null || !_floorOptions.contains(floor)) return;
    _setFloor(floor);
  }

  void _setFloor(int? floor) {
    if (_selectedFloor == floor) return;
    _selectedFloor = floor;
    update();
  }
}
