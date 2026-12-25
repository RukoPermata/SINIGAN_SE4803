import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../config/network/api_transport.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../data/repositories/session_repository.dart'
    show SessionSuperseded;
import '../../../data/services/submission_store.dart';
import '../../rooms/data/models/availability.dart';
import '../data/models/booking.dart';
import 'booking_submission_repository.dart';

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

  /// The activity day is inside the one-day submission cutoff.
  tooSoon,

  /// The room is inactive or closed for the day.
  closed,

  /// A class or approved booking overlaps the selected interval.
  occupied,

  /// No confirmed projection yet; the slot is unknown.
  unknown,

  /// The occupancy read failed; submission is blocked until retry succeeds.
  failed,
}

/// What one submit attempt produced.
enum BookingSubmitOutcome {
  /// The server confirmed a booking: open history.
  confirmed,

  /// A definite refusal (400/401/403/409). The draft stays editable; a 409
  /// also refreshed the selected day so the new occupancy is visible.
  refused,

  /// The outcome is ambiguous (timeout, outage, 5xx, malformed reply). The
  /// attempt stays stored under its key so an explicit retry is safe.
  unresolved,

  /// Nothing was sent: a blocked slot, a submit already in flight, or a draft
  /// with no durable owner.
  blocked,
}

/// ViewModel for the booking form.
///
/// Validates the *edited* day and time against the same authenticated
/// occupancy projection the calendar uses, never against personal history.
/// A draft can always be edited while availability is unknown or failed;
/// only submission is blocked until a confirmed free slot is known.
///
/// Submission runs through the durable attempt owner
/// ([BookingSubmissionRepository]): the exact input and its opaque key are
/// persisted before the POST, and a repeat submit of the identical draft
/// reconciles that attempt by key instead of treating it as a fresh
/// availability check — so a retry still works when the room no longer accepts
/// new bookings.
class BookingFormViewModel extends GetxController {
  BookingFormViewModel({
    required this.roomId,
    required this.repository,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.submissions,
  });

  final String roomId;
  final BookingOccupancyRepository repository;

  /// Durable attempt owner; the production binding injects the repository.
  final BookingSubmissionRepository? submissions;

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

  /// Earliest activity day the picker offers, in Asia/Jakarta.
  ///
  /// The form cannot create a request inside the one-day submission cutoff, so
  /// the first selectable day is tomorrow in the campus zone.
  DateTime get firstSelectableDate {
    final today = CampusTime.wibNow();
    final start = DateTime(today.year, today.month, today.day);
    return start.add(const Duration(days: CampusTime.submissionLeadDays));
  }

  /// Latest activity day the picker offers, 60 days after the first.
  DateTime get lastSelectableDate =>
      firstSelectableDate.add(const Duration(days: 60));

  /// Confirmed projection for the selected day, or null while unknown.
  RoomAvailability? get availability =>
      repository.occupancyFor(roomId, civilDate);

  bool get isFailed => repository.occupancyFailedFor(roomId, civilDate);

  bool get isLoading => repository.occupancyLoading(roomId, civilDate);

  /// The exact draft input that would be submitted right now.
  SubmissionInput inputFor(String purpose) => SubmissionInput(
    roomId: roomId,
    date: civilDate,
    startTime: startTime,
    endTime: endTime,
    purpose: purpose.trim(),
  );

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

  /// Adopts a durable attempt written before an app restart.
  ///
  /// Reads only; nothing is submitted. A record for another account or API
  /// host is never adopted.
  Future<void> loadUnresolved() async {
    await submissions?.loadPendingSubmission();
    update();
  }

  /// The stored attempt for the signed-in account, when there is one.
  PendingSubmission? get unresolvedAttempt => submissions?.pendingSubmission;

  /// True when the current draft is byte-identical to the stored attempt.
  ///
  /// Such a draft is reconciled by key: submitting retries the stored attempt
  /// with its original key and input instead of a fresh availability check.
  bool get retriesUnresolvedAttempt {
    final pending = unresolvedAttempt;
    if (pending == null) return false;
    return pending.input.matches(
      SubmissionInput(
        roomId: roomId,
        date: civilDate,
        startTime: startTime,
        endTime: endTime,
        purpose: pending.input.purpose,
      ),
    );
  }

  /// Checks the currently selected interval against confirmed occupancy.
  ///
  /// Re-evaluated on every submit and on every edit, so a changed day or time
  /// is revalidated with the same rules the calendar uses.
  BookingSlotCheck checkSlot() => checkInterval(startTime, endTime);

  /// Checks an explicit interval on the selected day.
  ///
  /// The order matters for the message a student sees: a malformed interval or
  /// a start that already passed is reported first, then an unconfirmed or
  /// closed room, then a clash, and finally the one-day submission cutoff.
  BookingSlotCheck checkInterval(String from, String to) {
    final start = CampusTime.parseTimeMinutes(from);
    final end = CampusTime.parseTimeMinutes(to);
    if (start == null || end == null || start >= end) {
      return BookingSlotCheck.invalidInterval;
    }
    final now = CampusTime.currentInstant();
    if (CampusTime.hasReached(now, civilDate, from)) {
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
    if (CampusTime.isPastSubmissionCutoff(now, civilDate)) {
      return BookingSlotCheck.tooSoon;
    }
    return BookingSlotCheck.ok;
  }

  /// True only for a confirmed free interval with no unresolved ambiguity, or
  /// for an explicit same-key retry of the stored unresolved attempt.
  bool get canSubmit {
    if (_submitting) return false;
    if (retriesUnresolvedAttempt) return true;
    if (_uncertain) return false;
    return checkSlot() == BookingSlotCheck.ok;
  }

  /// Set when a submission outcome was ambiguous (a timeout or a lost reply).
  ///
  /// With a durable owner the stored attempt is what makes a retry safe, so a
  /// matching draft stays submittable and reuses the same key. Without one (a
  /// bare test model) a repeat create is held until cleared.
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

  bool _submitting = false;

  /// True while a submit is awaiting the server.
  bool get isSubmitting => _submitting;

  BookingSubmitOutcome? _lastOutcome;

  /// Outcome of the last submit, or null before the first one.
  BookingSubmitOutcome? get lastOutcome => _lastOutcome;

  String? _lastError;

  /// Message of the last refusal or block, when there was one.
  String? get lastError => _lastError;

  Booking? _confirmed;

  /// The confirmed booking of the last successful submit.
  Booking? get confirmedBooking => _confirmed;

  /// Submits the draft through the durable attempt owner.
  ///
  /// A double tap cannot issue a second request: while one submit is in
  /// flight the outcome is [BookingSubmitOutcome.blocked] and nothing is sent.
  /// The identical draft reuses the stored key, so a lost reply is reconciled
  /// rather than repeated; a 409 refreshes the selected day and keeps the
  /// draft so the purpose text survives.
  Future<BookingSubmitOutcome> submit({required String purpose}) async {
    if (_submitting) return BookingSubmitOutcome.blocked;
    final store = submissions;
    if (store == null) {
      // No durable owner: nothing can be sent safely.
      _lastOutcome = BookingSubmitOutcome.blocked;
      _lastError = 'This submission could not be sent.';
      update();
      return BookingSubmitOutcome.blocked;
    }
    final input = inputFor(purpose);
    if (!retriesUnresolvedAttempt) {
      if (_uncertain) {
        _lastOutcome = BookingSubmitOutcome.blocked;
        _lastError =
            'The previous submission could not be confirmed. '
            'Retry it from History before submitting again.';
        update();
        return BookingSubmitOutcome.blocked;
      }
      final check = checkSlot();
      if (check != BookingSlotCheck.ok) {
        _lastOutcome = BookingSubmitOutcome.blocked;
        _lastError = blockingMessage;
        update();
        return BookingSubmitOutcome.blocked;
      }
    }

    _submitting = true;
    _lastOutcome = null;
    _lastError = null;
    update();
    try {
      final attempt = await store.beginSubmission(input);
      final booking = await store.sendSubmission(attempt);
      _confirmed = booking;
      _uncertain = false;
      _lastOutcome = BookingSubmitOutcome.confirmed;
      return BookingSubmitOutcome.confirmed;
    } on SessionSuperseded {
      // The caller discards a completion from a superseded session.
      _lastOutcome = null;
      rethrow;
    } on ApiException catch (error) {
      _lastError = error.toString();
      if (error.kind == ApiErrorKind.conflict) {
        // The day changed under the draft: keep the purpose and refresh the
        // selected day so the new occupancy is visible before another try.
        _lastOutcome = BookingSubmitOutcome.refused;
        await reload();
      } else if (_isAmbiguous(error)) {
        _uncertain = true;
        _lastOutcome = BookingSubmitOutcome.unresolved;
      } else {
        _lastOutcome = BookingSubmitOutcome.refused;
      }
      return _lastOutcome!;
    } catch (error) {
      _lastError = error.toString();
      _uncertain = true;
      _lastOutcome = BookingSubmitOutcome.unresolved;
      return BookingSubmitOutcome.unresolved;
    } finally {
      _submitting = false;
      update();
    }
  }

  /// A timeout, an outage, a server error or a malformed reply leaves the
  /// outcome unknown: the attempt stays stored under its key.
  static bool _isAmbiguous(ApiException error) =>
      error.kind == ApiErrorKind.timeout ||
      error.kind == ApiErrorKind.offline ||
      error.kind == ApiErrorKind.server ||
      error.kind == ApiErrorKind.malformedResponse ||
      error.kind == ApiErrorKind.throttled;

  /// Human-readable reason the selected slot cannot be submitted.
  String? get blockingMessage {
    switch (checkSlot()) {
      case BookingSlotCheck.ok:
        return null;
      case BookingSlotCheck.invalidInterval:
        return 'End time must be after start time.';
      case BookingSlotCheck.past:
        return 'The selected start time has already passed.';
      case BookingSlotCheck.tooSoon:
        return 'Bookings must be submitted at least one day before the '
            'activity date (Asia/Jakarta).';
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
