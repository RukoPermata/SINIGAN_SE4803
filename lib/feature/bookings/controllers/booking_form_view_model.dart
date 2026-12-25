import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/helper/date_time_utils.dart';
import '../../rooms/data/models/availability.dart';

/// Occupancy source the booking form checks before submitting.
abstract interface class BookingOccupancyRepository {
  RoomAvailability? occupancyFor(String roomId, String date);
  bool occupancyFailedFor(String roomId, String date);
  bool occupancyLoading(String roomId, String date);
  Future<RoomAvailability?> refreshOccupancy(String roomId, String date);
  VoidCallback listen(VoidCallback listener);
}

/// Why a draft slot cannot be submitted right now.
enum BookingSlotCheck {
  /// Confirmed free: safe to submit.
  ok,

  /// Invalid times (unparseable, equal or reversed).
  invalidInterval,

  /// The selected start has already passed in Asia/Jakarta.
  past,

  /// The room is inactive or closed for the day.
  closed,

  /// A class or approved booking overlaps the selected interval.
  occupied,

  /// No confirmed projection yet; the slot is unknown.
  unknown,

  /// The occupancy read failed; submission is blocked until retry succeeds.
  failed,
}

/// ViewModel for the booking form.
///
/// Validates the *edited* day and time against the same authenticated
/// occupancy projection the calendar uses, never against personal history.
/// A draft can always be edited while availability is unknown or failed;
/// only submission is blocked until a confirmed free slot is known.
class BookingFormViewModel extends GetxController {
  BookingFormViewModel({
    required this.roomId,
    required this.repository,
    required this.date,
    required this.startTime,
    required this.endTime,
  });

  final String roomId;
  final BookingOccupancyRepository repository;

  /// Selected activity day (civil, no zone conversion).
  DateTime date;

  /// Selected `HH:mm` start and end.
  String startTime;
  String endTime;

  /// Monotonic sequence so a reply for an earlier draft edit cannot win.
  int _draftSeq = 0;
  int _appliedSeq = 0;

  /// Civil `YYYY-MM-DD` for the selected day.
  String get civilDate => CampusTime.formatCivil(date);

  /// Confirmed projection for the selected day, or null while unknown.
  RoomAvailability? get availability =>
      repository.occupancyFor(roomId, civilDate);

  bool get isFailed => repository.occupancyFailedFor(roomId, civilDate);

  bool get isLoading => repository.occupancyLoading(roomId, civilDate);

  /// The selected day changed; reload its occupancy and ignore older replies.
  void setDate(DateTime next) {
    if (_isSameDay(next, date)) return;
    date = next;
    _draftSeq++;
    update();
    reload();
  }

  void setStartTime(String value) {
    if (value == startTime) return;
    startTime = value;
    update();
  }

  void setEndTime(String value) {
    if (value == endTime) return;
    endTime = value;
    update();
  }

  /// Reads the occupancy for the selected day; keeps the draft on failure.
  Future<void> reload() async {
    final seq = _draftSeq;
    final result = await repository.refreshOccupancy(roomId, civilDate);
    // A reply for a superseded draft edit must not overwrite newer state.
    if (seq < _appliedSeq) return;
    _appliedSeq = seq;
    if (result != null) update();
  }

  /// Loads occupancy once on entry when the day is not confirmed yet.
  Future<void> ensureLoaded() async {
    if (availability != null) return;
    await reload();
  }

  /// Checks the currently selected interval against confirmed occupancy.
  ///
  /// Re-evaluated on every submit and on every edit, so a changed day or time
  /// is revalidated with the same rules the calendar uses.
  BookingSlotCheck checkSlot() => checkInterval(startTime, endTime);

  /// Checks an explicit interval on the selected day.
  BookingSlotCheck checkInterval(String from, String to) {
    final start = CampusTime.parseTimeMinutes(from);
    final end = CampusTime.parseTimeMinutes(to);
    if (start == null || end == null || start >= end) {
      return BookingSlotCheck.invalidInterval;
    }
    if (CampusTime.hasReached(CampusTime.currentInstant(), civilDate, from)) {
      return BookingSlotCheck.past;
    }
    if (isFailed) return BookingSlotCheck.failed;
    final projection = availability;
    if (projection == null) return BookingSlotCheck.unknown;
    if (!projection.roomActive || projection.isBlockedByBlackout) {
      return BookingSlotCheck.closed;
    }
    for (final interval in projection.occupiedIntervals) {
      final otherStart = CampusTime.parseTimeMinutes(interval.startTime);
      final otherEnd = CampusTime.parseTimeMinutes(interval.endTime);
      if (otherStart == null || otherEnd == null) {
        return BookingSlotCheck.unknown;
      }
      if (CampusTime.rangesOverlap(start, end, otherStart, otherEnd)) {
        return BookingSlotCheck.occupied;
      }
    }
    return BookingSlotCheck.ok;
  }

  /// True only for a confirmed free interval with no unresolved ambiguity.
  bool get canSubmit => !_uncertain && checkSlot() == BookingSlotCheck.ok;

  /// Set when a submission outcome was ambiguous (a timeout or a lost reply).
  ///
  /// Until durable key-based retry is wired (task 27a), a repeat create on an
  /// ambiguous outcome is blocked so a lost response can never produce two
  /// requests. The draft stays editable; only resubmission is held.
  bool _uncertain = false;

  bool get isUncertain => _uncertain;

  /// Records that the last submission outcome was ambiguous.
  void markUncertain() {
    if (_uncertain) return;
    _uncertain = true;
    update();
  }

  /// Clears the uncertain hold once an explicit retry or edit resolves it.
  void clearUncertain() {
    if (!_uncertain) return;
    _uncertain = false;
    update();
  }

  /// Human-readable reason the selected slot cannot be submitted.
  String? get blockingMessage {
    switch (checkSlot()) {
      case BookingSlotCheck.ok:
        return null;
      case BookingSlotCheck.invalidInterval:
        return 'End time must be after start time.';
      case BookingSlotCheck.past:
        return 'The selected start time has already passed.';
      case BookingSlotCheck.closed:
        return 'This room is inactive or closed on the selected day.';
      case BookingSlotCheck.occupied:
        return 'The selected time overlaps with a class, another booking, '
            'or a blackout period.';
      case BookingSlotCheck.unknown:
        return 'Availability for this day is not confirmed yet.';
      case BookingSlotCheck.failed:
        return 'Availability could not be loaded. Retry before submitting.';
    }
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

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
