import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../config/network/api_client.dart';
import '../data/models/booking.dart';

/// The confirmed booking owner the review reads and decides through.
///
/// The review resolves its booking by ID from this owner (never from a passed
/// snapshot), so a record replaced by another admin's decision is seen as it
/// is, and a refused decision never changes the row.
abstract interface class BookingReviewRepository {
  Booking? byId(String id);
  VoidCallback listen(VoidCallback listener);
  Future<void> approveBooking(String bookingId);
  Future<void> rejectBooking(String bookingId, String reason);
  Future<bool> refreshBookings();
}

/// What one decision attempt produced.
enum ReviewDecisionOutcome {
  /// The server confirmed the decision: the caller may close the screen.
  confirmed,

  /// The decision was refused (409/400/401/403). The screen stays open and the
  /// entered input is kept for another explicit try.
  refused,

  /// The outcome is ambiguous (timeout, outage, 5xx). The row was re-read by ID
  /// so a committed decision is still shown instead of being retried blindly.
  unresolved,

  /// Nothing was sent: a decision is already in flight, or there is no
  /// confirmed booking to decide.
  blocked,
}

/// ViewModel for the admin booking review screen (FR-13).
///
/// Resolves the booking by ID from the confirmed owner, guards repeat taps,
/// requires a nonblank rejection reason, and awaits confirmation before the
/// screen closes. A conflict or timeout re-reads the row by ID: a committed
/// decision is shown, an unresolved one keeps the input for an explicit retry.
class BookingReviewController extends GetxController with ReactiveRevision {
  BookingReviewController({required this.bookingId, required this.repository});

  /// The booking this review is for.
  final String bookingId;

  final BookingReviewRepository repository;

  final RxBool _deciding = false.obs;

  /// True while a decision is awaiting the server.
  bool get isDeciding => _deciding.value;

  final Rxn<ReviewDecisionOutcome> _lastOutcome = Rxn<ReviewDecisionOutcome>();

  /// Outcome of the last decision attempt, or null before the first one.
  ReviewDecisionOutcome? get lastOutcome => _lastOutcome.value;

  final RxnString _lastError = RxnString();

  /// Message of the last refusal, when there was one.
  String? get lastError => _lastError.value;

  /// The rejection reason the admin typed, kept across a refusal.
  final RxString _rejectionReason = ''.obs;

  String get rejectionReason => _rejectionReason.value;

  /// The confirmed booking, resolved by ID from the owner.
  Booking? get booking => repository.byId(bookingId);

  /// True when the resolved booking is still pending a decision.
  bool get isPending => booking?.status == BookingStatus.pending;

  /// True once the row was resolved at all.
  bool get hasBooking => booking != null;

  void setRejectionReason(String value) {
    if (_rejectionReason.value == value) return;
    _rejectionReason.value = value;
  }

  /// Approves the resolved booking, awaiting confirmation.
  ///
  /// A repeat tap while a decision is in flight sends nothing. On a conflict or
  /// timeout the row is re-read by ID: if the server committed the approval the
  /// outcome is [ReviewDecisionOutcome.confirmed], otherwise the screen stays
  /// open with the refusal reported.
  Future<ReviewDecisionOutcome> approve() =>
      _decide(() => repository.approveBooking(bookingId));

  /// Rejects the resolved booking with the entered reason.
  ///
  /// A blank reason is refused locally before any request, and the reason is
  /// kept on a refusal so the admin can retry.
  Future<ReviewDecisionOutcome> reject() {
    final reason = _rejectionReason.value.trim();
    if (reason.isEmpty) {
      _lastOutcome.value = ReviewDecisionOutcome.blocked;
      _lastError.value = 'A rejection reason is required.';
      return Future.value(ReviewDecisionOutcome.blocked);
    }
    return _decide(() => repository.rejectBooking(bookingId, reason));
  }

  Future<ReviewDecisionOutcome> _decide(Future<void> Function() action) async {
    if (_deciding.value) return ReviewDecisionOutcome.blocked;
    final current = booking;
    if (current == null || current.status != BookingStatus.pending) {
      _lastOutcome.value = ReviewDecisionOutcome.blocked;
      _lastError.value = 'This request has already been processed.';
      return ReviewDecisionOutcome.blocked;
    }

    _deciding.value = true;
    _lastOutcome.value = null;
    _lastError.value = null;
    try {
      await action();
      _lastOutcome.value = ReviewDecisionOutcome.confirmed;
      return ReviewDecisionOutcome.confirmed;
    } on SessionSuperseded {
      _lastOutcome.value = null;
      rethrow;
    } on ApiException catch (error) {
      _lastError.value = error.toString();
      if (_isAmbiguous(error)) {
        // Re-read by ID: a committed decision must not be retried blindly.
        await repository.refreshBookings();
        if (booking != null && booking!.status != BookingStatus.pending) {
          _lastOutcome.value = ReviewDecisionOutcome.confirmed;
          return ReviewDecisionOutcome.confirmed;
        }
        _lastOutcome.value = ReviewDecisionOutcome.unresolved;
      } else {
        _lastOutcome.value = ReviewDecisionOutcome.refused;
      }
      return _lastOutcome.value!;
    } catch (error) {
      _lastError.value = error.toString();
      _lastOutcome.value = ReviewDecisionOutcome.unresolved;
      return ReviewDecisionOutcome.unresolved;
    } finally {
      _deciding.value = false;
    }
  }

  /// A timeout, an outage, a server error or a malformed reply leaves the
  /// outcome unknown; a validation, auth or conflict refusal is definite.
  static bool _isAmbiguous(ApiException error) =>
      error.kind == ApiErrorKind.timeout ||
      error.kind == ApiErrorKind.offline ||
      error.kind == ApiErrorKind.server ||
      error.kind == ApiErrorKind.malformedResponse ||
      error.kind == ApiErrorKind.throttled;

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
