import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../data/repositories/room_repository.dart';
import '../../../data/repositories/schedule_repository.dart';
import '../../rooms/data/models/room.dart';
import '../data/models/blackout_period.dart';
import '../data/models/regular_schedule.dart';

class ScheduleManagementController extends GetxController
    with ReactiveRevision {
  ScheduleManagementController({
    ScheduleRepository? schedules,
    RoomRepository? rooms,
  }) : _schedules = schedules ?? ScheduleRepository.instance,
       _roomRepository = rooms ?? RoomRepository.instance {
    _roomRepository.watch(_onRoomChange);
    _schedules.addListener(_notify);
    _roomRepository.addListener(_notify);
  }

  final ScheduleRepository _schedules;
  final RoomRepository _roomRepository;

  /// Reconciles dependent filters whenever a room is confirmed deleted or
  /// changed, so an older list cannot resurrect a removed room filter.
  void _onRoomChange(RoomChange change) {
    final deletedId = change.deletedId;
    if (deletedId != null && _selectedRoomFilter.value == deletedId) {
      _selectedRoomFilter.value = null;
    }
    _notify();
  }

  bool _closed = false;

  void _notify() {
    if (_closed) return;
    update();
  }

  @override
  void onClose() {
    _closed = true;
    _roomRepository.unwatch(_onRoomChange);
    _schedules.removeListener(_notify);
    _roomRepository.removeListener(_notify);
    super.onClose();
  }

  static const String blackoutAll = 'all';
  static const String blackoutActive = 'active';
  static const String blackoutInactive = 'inactive';

  /// Day chips: "All Days" plus Monday..Saturday.
  static const List<({String name, int? value})> dayOptions = [
    (name: 'All Days', value: null),
    (name: 'Monday', value: 1),
    (name: 'Tuesday', value: 2),
    (name: 'Wednesday', value: 3),
    (name: 'Thursday', value: 4),
    (name: 'Friday', value: 5),
    (name: 'Saturday', value: 6),
  ];

  final RxnInt _selectedDayFilter = RxnInt();
  final RxnString _selectedRoomFilter = RxnString();
  final RxString _blackoutFilter = blackoutAll.obs;

  int? get selectedDayFilter => _selectedDayFilter.value;

  /// Cleared once the selected room is confirmed gone from the room list, so
  /// the dropdown never binds a value missing from its items.
  String? get selectedRoomFilter {
    final roomId = _selectedRoomFilter.value;
    if (roomId != null && !rooms.any((room) => room.id == roomId)) {
      _selectedRoomFilter.value = null;
    }
    return _selectedRoomFilter.value;
  }

  String get blackoutFilter => _blackoutFilter.value;

  List<RegularSchedule> get regularSchedules => _schedules.schedules;
  List<BlackoutPeriod> get blackoutPeriods => _schedules.blackouts;
  List<Room> get rooms => _roomRepository.rooms;

  bool get schedulesFailed => _schedules.schedulesFailed;
  bool get blackoutsFailed => _schedules.blackoutsFailed;

  Future<void> retrySchedules() => _schedules.refreshSchedules();
  Future<void> retryBlackouts() => _schedules.refreshBlackouts();

  /// Toggle, delete and create commands; screens await confirmation from here.
  Future<void> toggleScheduleStatus(String id, {bool? isActive}) =>
      _schedules.toggleRegularScheduleStatus(id, isActive: isActive);

  Future<void> addScheduleInput(ClassInput input) =>
      _schedules.addRegularScheduleInput(input);

  Future<void> deleteSchedule(String id) =>
      _schedules.deleteRegularSchedule(id);

  Future<void> toggleBlackout(String id, {bool? isActive}) =>
      _schedules.toggleBlackoutStatus(id, isActive: isActive);

  Future<void> addBlackout(ClosureInput input) =>
      _schedules.addBlackoutInput(input);

  Future<void> deleteBlackout(String id) => _schedules.deleteBlackoutPeriod(id);

  /// Regular schedules matching the day & room filters, Monday..Saturday then
  /// by start time.
  List<RegularSchedule> get filteredSchedules {
    final filtered = regularSchedules.where((schedule) {
      if (_selectedDayFilter.value != null &&
          schedule.dayOfWeek != _selectedDayFilter.value) {
        return false;
      }
      final roomId = selectedRoomFilter;
      if (roomId != null && schedule.roomId != roomId) {
        return false;
      }
      return true;
    }).toList();
    filtered.sort((a, b) {
      final dayCmp = a.dayOfWeek.compareTo(b.dayOfWeek);
      if (dayCmp != 0) return dayCmp;
      return a.startTime.compareTo(b.startTime);
    });
    return filtered;
  }

  bool get hasScheduleFilters =>
      _selectedDayFilter.value != null || selectedRoomFilter != null;

  int get activeBlackoutCount =>
      blackoutPeriods.where((period) => period.isActive).length;
  int get inactiveBlackoutCount => blackoutPeriods.length - activeBlackoutCount;

  /// Blackouts matching the active status filter.
  List<BlackoutPeriod> get filteredBlackouts => blackoutPeriods.where((period) {
    if (_blackoutFilter.value == blackoutActive) return period.isActive;
    if (_blackoutFilter.value == blackoutInactive) return !period.isActive;
    return true;
  }).toList();

  void setDayFilter(int? value) {
    if (_selectedDayFilter.value == value) return;
    _selectedDayFilter.value = value;
  }

  void setRoomFilter(String? value) {
    if (_selectedRoomFilter.value == value) return;
    _selectedRoomFilter.value = value;
  }

  void resetScheduleFilters() {
    if (!hasScheduleFilters) return;
    _selectedDayFilter.value = null;
    _selectedRoomFilter.value = null;
  }

  void setBlackoutFilter(String value) {
    if (_blackoutFilter.value == value) return;
    _blackoutFilter.value = value;
  }
}
