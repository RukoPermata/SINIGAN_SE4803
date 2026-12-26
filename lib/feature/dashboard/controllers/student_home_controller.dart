import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../data/repositories/room_repository.dart';
import '../../../data/repositories/session_repository.dart';
import '../../rooms/controllers/room_catalog_controller.dart';
import '../../rooms/data/models/room.dart';

/// ViewModel for the student Home tab.
///
/// Derives the greeting from the confirmed session identity and the floor
/// chips from the shared catalog, so no name or floor list is hardcoded here.
class StudentHomeTabController extends GetxController with ReactiveRevision {
  StudentHomeTabController({
    RoomCatalogRepository? store,
    String Function()? readName,
  }) : _store = store ?? RoomRepository.instance,
       _readName = readName ?? _sessionDisplayName;

  final RoomCatalogRepository _store;
  final String Function() _readName;

  static const String _allFloorsLabel = 'All Floors';

  final RxnInt _selectedFloor = RxnInt();
  int? get selectedFloor => _selectedFloor.value;

  /// Confirmed display name from the session; empty until known.
  String get displayName => _readName().trim();

  /// Greeting for the signed-in student; no fixed placeholder name.
  String get greeting => displayName.isEmpty ? 'Halo!' : 'Halo, $displayName!';

  /// Floors that appear in the catalog, ascending.
  List<int> get floors {
    final values = _store.rooms.map((room) => room.floor).toSet().toList()
      ..sort();
    return values;
  }

  /// Floor chips: "All Floors" plus every floor offered by the catalog.
  List<String> get floorLabels => [
    _allFloorsLabel,
    ...floors.map((floor) => 'Floor $floor'),
  ];

  String get selectedFloorLabel => _selectedFloor.value == null
      ? _allFloorsLabel
      : 'Floor ${_selectedFloor.value}';

  /// Active rooms on the selected floor, in store order.
  List<Room> get rooms => _store.rooms
      .where(
        (room) =>
            room.isActive &&
            (_selectedFloor.value == null ||
                room.floor == _selectedFloor.value),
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
    if (floor == null || !floors.contains(floor)) return;
    _setFloor(floor);
  }

  void _setFloor(int? floor) {
    if (_selectedFloor.value == floor) return;
    _selectedFloor.value = floor;
  }

  VoidCallback? _unsubscribe;
  VoidCallback? _unsubscribeAuth;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = _store.listen(_onCatalogChanged);
    _unsubscribeAuth = _readName == _sessionDisplayName
        ? SessionRepository.instance.addListener(update)
        : null;
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    _unsubscribeAuth?.call();
    super.onClose();
  }

  static String _sessionDisplayName() => SessionRepository.instance.displayName;

  void _onCatalogChanged() {
    // A floor removed by an admin edit must not keep the home filtered to an
    // empty list; fall back to all floors.
    if (_selectedFloor.value != null &&
        !floors.contains(_selectedFloor.value)) {
      _selectedFloor.value = null;
    }
  }
}
