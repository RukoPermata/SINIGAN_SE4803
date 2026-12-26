import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../core/helper/date_time_utils.dart';
import '../../rooms/data/models/availability.dart';

/// Occupancy source the calendar reads from.
abstract interface class RoomOccupancyRepository {
  RoomAvailability? occupancyFor(String roomId, String date);
  bool occupancyFailedFor(String roomId, String date);
  bool occupancyLoading(String roomId, String date);
  Future<RoomAvailability?> refreshOccupancy(String roomId, String date);
  VoidCallback listen(VoidCallback listener);
}

/// Why a calendar slot cannot be booked right now.
enum SlotState {
  /// Confirmed free: no class, approval or closure covers it and it is future.
  free,

  /// Confirmed occupied by a class, an approved booking or a closure.
  booked,

  /// Confirmed room is inactive or closed for the whole day.
  closed,

  /// Its start has passed by campus time.
  past,

  /// No confirmed projection for the day yet.
  unknown,
}

/// ViewModel for the weekly room calendar.
///
/// Holds the selected WIB day and derives every slot from the confirmed
/// occupancy projection. Unknown, loading, stale or failed availability never
/// enables a slot, and the selected day survives errors and retries.
class RoomCalendarController extends GetxController with ReactiveRevision {
  RoomCalendarController({
    required this.roomId,
    required this.repository,
    DateTime? today,
  }) : _today = today ?? _wibToday();

  final String roomId;
  final RoomOccupancyRepository repository;
  final DateTime _today;

  static const int openHour = 7;
  static const int closeHour = 21;

  static DateTime _wibToday() {
    final now = CampusTime.wibNow();
    return DateTime(now.year, now.month, now.day);
  }

  late final List<DateTime> days = List.generate(
    7,
    (i) => _today.add(Duration(days: i)),
  );

  late String _selectedDate = CampusTime.formatCivil(days.first);

  String get selectedDate => _selectedDate;

  DateTime get selectedDay =>
      CampusTime.parseCivilDate(_selectedDate) ?? days.first;

  /// The seven civil dates offered by the strip.
  List<String> get dayDates =>
      days.map((d) => CampusTime.formatCivil(d)).toList();

  /// The confirmed projection for the selected day, or null while unknown.
  RoomAvailability? get availability =>
      repository.occupancyFor(roomId, _selectedDate);

  bool get isFailed => repository.occupancyFailedFor(roomId, _selectedDate);

  bool get isLoading => repository.occupancyLoading(roomId, _selectedDate);

  /// Selects a civil date from the strip; ignores dates outside the strip.
  void selectDate(String date) {
    if (!dayDates.contains(date) || date == _selectedDate) return;
    _selectedDate = date;
    update();
  }

  /// Re-reads the selected day; the selection is preserved on failure.
  Future<void> reload() => repository.refreshOccupancy(roomId, _selectedDate);

  /// Reads the selected day if it has no confirmed projection yet.
  Future<void> ensureLoaded() async {
    if (availability != null) return;
    await reload();
  }

  /// State of the hourly slot `[startTime, endTime)` on the selected day.
  ///
  /// A past start is checked against campus time, so a device in another zone
  /// agrees. An unconfirmed day yields [SlotState.unknown] and never a free
  /// slot.
  SlotState slotState(String startTime, String endTime) {
    final date = _selectedDate;
    if (CampusTime.hasReached(CampusTime.currentInstant(), date, startTime)) {
      return SlotState.past;
    }
    final projection = availability;
    if (projection == null) return SlotState.unknown;
    if (!projection.roomActive) return SlotState.closed;
    if (projection.isBlockedByBlackout) return SlotState.closed;

    final start = CampusTime.parseTimeMinutes(startTime);
    final end = CampusTime.parseTimeMinutes(endTime);
    if (start == null || end == null || start >= end) return SlotState.unknown;

    for (final interval in projection.occupiedIntervals) {
      final otherStart = CampusTime.parseTimeMinutes(interval.startTime);
      final otherEnd = CampusTime.parseTimeMinutes(interval.endTime);
      if (otherStart == null || otherEnd == null) return SlotState.unknown;
      if (CampusTime.rangesOverlap(start, end, otherStart, otherEnd)) {
        return SlotState.booked;
      }
    }
    return SlotState.free;
  }

  /// True only for a confirmed free slot; unknown or failed days never book.
  bool canBook(String startTime, String endTime) =>
      slotState(startTime, endTime) == SlotState.free;

  VoidCallback? _unsubscribe;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = repository.listen(update);
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    super.onClose();
  }
}
