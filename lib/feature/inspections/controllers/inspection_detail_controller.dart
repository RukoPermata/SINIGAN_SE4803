import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../config/network/api_client.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../bookings/data/models/booking.dart';
import '../../rooms/data/models/room.dart';
import 'inspection_presentation.dart';

/// The confirmed booking and room owners the inspection detail reads and
/// decides through.
///
/// The detail resolves its booking **by ID** from the single owner (never from
/// a passed snapshot), so a record replaced elsewhere is shown as it is, and a
/// decision is bound to the exact evidence revision the admin displayed.
abstract interface class InspectionDetailRepository {
  Booking? byId(String id);
  Room? roomFor(String roomId);
  VoidCallback listen(VoidCallback listener);

  /// Rereads one booking by ID from the server (the detail snapshot).
  Future<Booking?> rereadBooking(String bookingId);

  /// Sends the decision with the displayed evidence revision.
  Future<Booking> inspectWithEvidence(
    String bookingId,
    String inspectionStatus, {
    required String evidenceRevision,
    String? notes,
  });
}

/// Which side of the before/after pair an image belongs to.
enum InspectionPhotoSide { before, after }

/// How one displayed photo currently stands.
enum EvidenceImageState {
  /// Not shown yet: the image is still loading, or the pair changed.
  loading,

  /// Displayed successfully from the current revision.
  loaded,

  /// The image failed to load: retry, never placeholder proof.
  failed,
}

/// What one decision attempt produced.
enum InspectionDecisionOutcome {
  /// The server confirmed the decision: the caller may close the screen.
  confirmed,

  /// A definite refusal (validation, auth, forbidden). The notes are kept and
  /// nothing is dismissed.
  refused,

  /// The outcome is unresolved (409, timeout, outage, 5xx or a malformed
  /// reply). The row was reread by ID and is still pending, so the admin must
  /// redisplay both current images and decide again explicitly.
  unresolved,

  /// The reread shows a persisted decision: it is shown as final. Nothing is
  /// resubmitted.
  alreadyDecided,

  /// Nothing was sent: a decision is already in flight, the record is not
  /// eligible, or the displayed pair is not proven.
  blocked,
}

/// ViewModel for the admin room-condition inspection detail (FR-15..FR-18).
///
/// It applies the queue's evidence and prediction rules to one record:
///
/// - a decision is enabled only after **both** images of the **same** revision
///   have displayed successfully, so a mixed or stale pair can never submit;
/// - a changed pair resets both display checks, and a late load from a previous
///   revision is ignored;
/// - the revision sent with the decision is the one that was displayed, never
///   the newest repository value;
/// - manual review works without any analysis: a missing prediction never
///   blocks a valid decision;
/// - the decision is submitted once, the notes are kept on failure, and a 409
///   or a lost reply rereads by ID — showing a final decision as final, or
///   requiring a redisplay and an explicit new decision. Nothing is ever
///   resubmitted automatically.
class InspectionDetailController extends GetxController with ReactiveRevision {
  InspectionDetailController({
    required this.bookingId,
    required this.repository,
    DateTime Function()? clock,
    this.analysisSource,
  }) : _clock = clock ?? CampusTime.currentInstant;

  /// The booking under inspection.
  final String bookingId;

  final InspectionDetailRepository repository;
  final DateTime Function() _clock;

  /// Provenance stated explicitly by a caller that can prove it (a controlled
  /// fixture). Without it the provenance is derived from the record and is
  /// never guessed from the stored score.
  final AnalysisSource? analysisSource;

  /// The confirmed booking, resolved by ID from the owner.
  Booking? get booking => repository.byId(bookingId);

  /// True once the booking was resolved at all.
  bool get hasBooking => booking != null;

  /// The shared truthful presentation of this record (queue rules).
  InspectionPresentation? get presentation {
    final current = booking;
    if (current == null) return null;
    return InspectionPresentation.from(
      current,
      targetLayout: repository.roomFor(current.roomId)?.targetLayout,
      source: analysisSource,
      now: _clock(),
    );
  }

  // ==========================================
  // DISPLAYED EVIDENCE
  // ==========================================

  final RxnString _displayedRevision = RxnString();

  /// The evidence revision the screen is currently displaying, or null when
  /// the record has no proven pair.
  String? get displayedRevision => _displayedRevision.value;

  final Rx<EvidenceImageState> _beforeState = EvidenceImageState.loading.obs;
  final Rx<EvidenceImageState> _afterState = EvidenceImageState.loading.obs;

  EvidenceImageState get beforeState => _beforeState.value;
  EvidenceImageState get afterState => _afterState.value;

  final RxInt _beforeAttempt = 0.obs;
  final RxInt _afterAttempt = 0.obs;

  /// Retry counter per side; a bump rebuilds that image.
  int attemptFor(InspectionPhotoSide side) => side == InspectionPhotoSide.before
      ? _beforeAttempt.value
      : _afterAttempt.value;

  /// The URL currently shown for one side, or null when the pair is missing.
  String? photoUrl(InspectionPhotoSide side) {
    final current = booking;
    if (current == null) return null;
    final url = side == InspectionPhotoSide.before
        ? current.beforePhotoUrl
        : current.afterPhotoUrl;
    final trimmed = url?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  bool get _closed => _disposed;
  bool _disposed = false;

  /// True when both images of the displayed revision have displayed.
  bool get bothImagesDisplayed =>
      _beforeState.value == EvidenceImageState.loaded &&
      _afterState.value == EvidenceImageState.loaded;

  /// True when the displayed pair is proven and belongs to one revision.
  bool get hasDisplayedPair =>
      _displayedRevision.value != null &&
      _displayedRevision.value == booking?.provenEvidenceRevision;

  /// True when the decision buttons are enabled.
  ///
  /// Requires an eligible record (approved, past its WIB end, pending) whose
  /// displayed pair is proven and whose two images have both displayed from
  /// that one revision. A missing analysis never blocks it.
  bool get canSubmitDecision {
    if (_submitting.value) return false;
    final current = presentation;
    if (current == null || !current.canDecide) return false;
    if (!hasDisplayedPair) return false;
    return bothImagesDisplayed;
  }

  /// Why the decision is blocked, for the screen to state plainly.
  String get blockedReason {
    final current = presentation;
    if (current == null) return 'This record is not in the confirmed list.';
    if (current.isDecided) {
      return 'A decision is already recorded for this record.';
    }
    if (!current.canDecide) return current.evidenceMessage;
    if (!hasDisplayedPair) {
      return 'Awaiting evidence: the server has not confirmed this photo pair.';
    }
    if (_beforeState.value == EvidenceImageState.failed ||
        _afterState.value == EvidenceImageState.failed) {
      return 'Retry the photo that failed to load before deciding.';
    }
    if (!bothImagesDisplayed) {
      return 'Both photos must finish loading before a decision.';
    }
    return 'Ready: both photos of one confirmed pair are displayed.';
  }

  /// Reports that one image displayed successfully.
  ///
  /// A load from an older revision, or for a URL that is no longer part of the
  /// displayed pair, is ignored so a late image can never complete a mixed
  /// pair.
  void markImageLoaded(
    InspectionPhotoSide side, {
    required String revision,
    required String url,
  }) {
    if (_closed) return;
    if (revision != _displayedRevision.value) return;
    if (photoUrl(side) != url) return;
    if (side == InspectionPhotoSide.before) {
      if (_beforeState.value == EvidenceImageState.loaded) return;
      _beforeState.value = EvidenceImageState.loaded;
    } else {
      if (_afterState.value == EvidenceImageState.loaded) return;
      _afterState.value = EvidenceImageState.loaded;
    }
  }

  /// Reports that one image failed to load: the side is not proof, and the
  /// screen offers a retry instead of a placeholder.
  void markImageFailed(
    InspectionPhotoSide side, {
    required String revision,
    required String url,
  }) {
    if (_closed) return;
    if (revision != _displayedRevision.value) return;
    if (photoUrl(side) != url) return;
    if (side == InspectionPhotoSide.before) {
      if (_beforeState.value == EvidenceImageState.failed) return;
      _beforeState.value = EvidenceImageState.failed;
    } else {
      if (_afterState.value == EvidenceImageState.failed) return;
      _afterState.value = EvidenceImageState.failed;
    }
  }

  /// Retries one failed image: the side goes back to loading and the image is
  /// rebuilt. The other side keeps its own state.
  void retryImage(InspectionPhotoSide side) {
    if (_closed) return;
    if (side == InspectionPhotoSide.before) {
      _beforeAttempt.value++;
      _beforeState.value = EvidenceImageState.loading;
    } else {
      _afterAttempt.value++;
      _afterState.value = EvidenceImageState.loading;
    }
  }

  /// Resets both display checks so the current pair must be shown again.
  void _resetDisplayChecks({bool rebuildImages = true}) {
    _beforeState.value = EvidenceImageState.loading;
    _afterState.value = EvidenceImageState.loading;
    if (rebuildImages) {
      _beforeAttempt.value++;
      _afterAttempt.value++;
    }
  }

  /// Adopts the record's current proven revision, resetting both checks when
  /// the pair changed.
  void _syncEvidence() {
    final current = booking?.provenEvidenceRevision;
    if (current == _displayedRevision.value) return;
    _displayedRevision.value = current;
    _resetDisplayChecks();
  }

  // ==========================================
  // NOTES AND SUBMISSION
  // ==========================================

  final RxString _notes = ''.obs;

  /// The inspection note the admin typed; kept across a failure.
  String get notes => _notes.value;

  void setNotes(String value) {
    if (_notes.value == value) return;
    _notes.value = value;
    update();
  }

  final RxBool _submitting = false.obs;

  /// True while a decision is awaiting the server.
  bool get isSubmitting => _submitting.value;

  final Rxn<InspectionDecisionOutcome> _lastOutcome =
      Rxn<InspectionDecisionOutcome>();
  final RxnString _lastError = RxnString();

  /// Outcome of the last decision attempt, or null before the first one.
  InspectionDecisionOutcome? get lastOutcome => _lastOutcome.value;

  /// Message of the last refusal or unresolved outcome.
  String? get lastError => _lastError.value;

  /// True once a reread showed a persisted decision that this attempt did not
  /// record (another admin, or a committed reply that was lost).
  bool get decidedElsewhere =>
      _lastOutcome.value == InspectionDecisionOutcome.alreadyDecided;

  /// Records a decision with the displayed evidence revision.
  ///
  /// A repeat tap while a decision is in flight sends nothing. A 409 or a lost
  /// reply rereads by ID: a persisted decision is shown as final, and a still
  /// pending record requires both current images to be displayed again before
  /// an explicit new decision. The notes are always kept.
  Future<InspectionDecisionOutcome> submitDecision(
    String inspectionStatus,
  ) async {
    if (_submitting.value) return InspectionDecisionOutcome.blocked;
    if (inspectionStatus != 'verified' && inspectionStatus != 'flagged') {
      _lastError.value = 'Unknown inspection status.';
      _lastOutcome.value = InspectionDecisionOutcome.blocked;
      return InspectionDecisionOutcome.blocked;
    }
    final current = presentation;
    final revision = _displayedRevision.value;
    if (current == null || !canSubmitDecision || revision == null) {
      _lastError.value = blockedReason;
      _lastOutcome.value = InspectionDecisionOutcome.blocked;
      return InspectionDecisionOutcome.blocked;
    }

    final trimmedNotes = _notes.value.trim();
    _submitting.value = true;
    _lastOutcome.value = null;
    _lastError.value = null;
    try {
      await repository.inspectWithEvidence(
        bookingId,
        inspectionStatus,
        evidenceRevision: revision,
        notes: trimmedNotes.isEmpty ? null : trimmedNotes,
      );
      _lastOutcome.value = InspectionDecisionOutcome.confirmed;
      return InspectionDecisionOutcome.confirmed;
    } on SessionSuperseded {
      _lastOutcome.value = null;
      rethrow;
    } on ApiException catch (error) {
      _lastError.value = error.toString();
      if (_isAmbiguous(error) || _isConflict(error)) {
        // Never resubmit automatically: reread by ID first. A 409 means the
        // server's evidence or decision moved on, so the reread tells which.
        final reread = await repository.rereadBooking(bookingId);
        final resolved = reread ?? booking;
        if (resolved != null && resolved.inspectionStatus != 'pending') {
          _lastOutcome.value = InspectionDecisionOutcome.alreadyDecided;
          return InspectionDecisionOutcome.alreadyDecided;
        }
        // Still pending: the displayed pair is no longer trusted, so both
        // images must be displayed again for an explicit new decision.
        _displayedRevision.value = resolved?.provenEvidenceRevision;
        _resetDisplayChecks();
        _lastOutcome.value = InspectionDecisionOutcome.unresolved;
        return InspectionDecisionOutcome.unresolved;
      }
      _lastOutcome.value = InspectionDecisionOutcome.refused;
      return InspectionDecisionOutcome.refused;
    } catch (error) {
      _lastError.value = error.toString();
      final reread = await repository.rereadBooking(bookingId);
      final resolved = reread ?? booking;
      if (resolved != null && resolved.inspectionStatus != 'pending') {
        _lastOutcome.value = InspectionDecisionOutcome.alreadyDecided;
        return InspectionDecisionOutcome.alreadyDecided;
      }
      _displayedRevision.value = resolved?.provenEvidenceRevision;
      _resetDisplayChecks();
      _lastOutcome.value = InspectionDecisionOutcome.unresolved;
      return InspectionDecisionOutcome.unresolved;
    } finally {
      _submitting.value = false;
    }
  }

  /// Re-reads this record by ID, resetting both display checks when the photo
  /// pair (and therefore its revision) changed.
  ///
  /// Named [reload] (not `refresh`) so it never shadows the GetX notifier's
  /// internal `refresh()`, which `update()` depends on.
  Future<void> reload() async {
    await repository.rereadBooking(bookingId);
    if (_closed) return;
    _syncEvidence();
    update();
  }

  /// A timeout, an outage, a server error or a malformed reply leaves the
  /// outcome unknown; a validation, auth or forbidden refusal is definite.
  static bool _isAmbiguous(ApiException error) =>
      error.kind == ApiErrorKind.timeout ||
      error.kind == ApiErrorKind.offline ||
      error.kind == ApiErrorKind.server ||
      error.kind == ApiErrorKind.malformedResponse ||
      error.kind == ApiErrorKind.throttled ||
      error.statusCode == null ||
      (error.statusCode! >= 500 && error.statusCode! <= 599);

  /// A conflict means the server refused because the record moved on (a stale
  /// revision, another admin's decision or a closed inspection). The reread
  /// tells which, so the admin sees a final decision or redisplays the pair.
  static bool _isConflict(ApiException error) =>
      error.kind == ApiErrorKind.conflict || error.statusCode == 409;

  VoidCallback? _unsubscribe;

  void _onRepositoryChanged() {
    if (_closed) return;
    _syncEvidence();
    update();
  }

  @override
  void onInit() {
    super.onInit();
    _syncEvidence();
    _unsubscribe = repository.listen(_onRepositoryChanged);
  }

  @override
  void onClose() {
    _disposed = true;
    _unsubscribe?.call();
    super.onClose();
  }
}
