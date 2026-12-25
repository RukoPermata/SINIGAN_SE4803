import '../../bookings/data/models/booking.dart';
import '../../../core/helper/date_time_utils.dart';

/// Where a stored CV analysis came from, as far as the client can prove.
///
/// The API returns no provenance for a stored analysis, so a stored prediction
/// is [unknown] — never attributed by guesswork from its score. Only an
/// explicitly stated source (a controlled fixture, or a future wire field) can
/// be [mock] or [external].
enum AnalysisSource {
  /// No stored prediction at all: "not analyzed".
  none,

  /// The simulated fallback: labelled simulated, never a room check.
  mock,

  /// An analysis the server attributed to an external model.
  external,

  /// A stored prediction with no provenance: never shown as inference.
  unknown,
}

/// Truthful presentation of one inspection record, shared by the queue card
/// and the detail screen so both views state exactly the same facts.
///
/// The rules it enforces:
/// - the badge reflects the **persisted** inspection status, so a flagged
///   record is never counted or shown as verified;
/// - the target is the **real** room target, and a missing or blank target is
///   unknown, never 'Standard';
/// - a stored analysis is never presented as real inference: no confidence
///   percentage, no model name, no layout-match claim and no verified badge is
///   derived from it;
/// - only an approved booking at or after its WIB end, with both photos
///   present and a proven evidence revision, is actionable — and missing
///   analysis alone never blocks that manual decision.
class InspectionPresentation {
  const InspectionPresentation({
    required this.booking,
    required this.targetLayout,
    required this.source,
    this.now,
  });

  /// Presentation for [booking] in a room whose target layout is
  /// [targetLayout] (null means the room is unknown, never 'Standard').
  ///
  /// [source] states the provenance explicitly when a caller can prove it;
  /// without it the provenance is derived from the record and is never guessed
  /// from the stored score.
  factory InspectionPresentation.from(
    Booking booking, {
    String? targetLayout,
    AnalysisSource? source,
    DateTime? now,
  }) {
    return InspectionPresentation(
      booking: booking,
      targetLayout: targetLayout,
      source: source ?? analysisSourceOf(booking),
      now: now,
    );
  }

  final Booking booking;

  /// The real target layout of the current room, or null when unknown.
  final String? targetLayout;

  /// The provenance of the stored analysis, or [AnalysisSource.none].
  final AnalysisSource source;

  /// The instant the eligibility check reads; defaults to the campus clock.
  final DateTime? now;

  /// Provenance derived from the record alone.
  ///
  /// A row with no prediction is [AnalysisSource.none]; a row with a stored
  /// prediction but no provenance is [AnalysisSource.unknown]. The current API
  /// discards the CV source, so a stored score is never assumed to be real
  /// inference and is never backfilled from the numbers.
  static AnalysisSource analysisSourceOf(Booking booking) {
    final predicted = booking.predictedLayout?.trim() ?? '';
    if (predicted.isEmpty) return AnalysisSource.none;
    return AnalysisSource.unknown;
  }

  /// Whether this record qualifies for a first inspection decision.
  ///
  /// Only an approved booking at or after its WIB end, with both photos
  /// present and a proven evidence revision, is actionable. A matching
  /// prediction never implies verification and missing analysis never blocks
  /// the manual decision.
  static bool isActionable(Booking booking, {DateTime? now}) {
    if (booking.status != BookingStatus.approved) return false;
    if (booking.inspectionStatus != 'pending') return false;
    // The proven revision already requires both nonblank photo references.
    if (booking.provenEvidenceRevision == null) return false;
    final instant = now ?? CampusTime.currentInstant();
    return CampusTime.hasReached(
      instant,
      CampusTime.formatCivil(booking.date),
      booking.endTime,
    );
  }

  /// The persisted inspection status, normalized to the three known states.
  String get inspectionStatus {
    final status = booking.inspectionStatus;
    return kInspectionStatuses.contains(status) ? status : 'pending';
  }

  /// True once a human decision is persisted (verified or flagged).
  bool get isDecided => inspectionStatus != 'pending';

  /// True when this record may still receive a first decision.
  bool get canDecide => isActionable(booking, now: now);

  /// True when a pending record still waits for usable evidence.
  bool get awaitingEvidence => inspectionStatus == 'pending' && !canDecide;

  /// Badge status/label from the persisted decision, never from an analysis.
  String get badgeStatus {
    switch (inspectionStatus) {
      case 'verified':
        return 'approved';
      case 'flagged':
        return 'rejected';
      default:
        return 'pending';
    }
  }

  String get badgeLabel {
    switch (inspectionStatus) {
      case 'verified':
        return 'Verified';
      case 'flagged':
        return 'Flagged';
      default:
        return canDecide ? 'Needs Review' : 'Awaiting Evidence';
    }
  }

  /// The real target layout, or 'Unknown' when the room is missing or blank.
  String get targetLayoutLabel {
    final target = targetLayout?.trim() ?? '';
    return target.isEmpty ? 'Unknown' : target;
  }

  /// One-line headline of the stored analysis, truthful about its provenance.
  String get analysisHeadline {
    switch (source) {
      case AnalysisSource.none:
        return 'Not analyzed';
      case AnalysisSource.mock:
        return 'Simulated analysis (mock)';
      case AnalysisSource.unknown:
        return 'Analysis source unverified';
      case AnalysisSource.external:
        return 'External analysis recorded';
    }
  }

  /// The full sentence shown under the headline. Never a score, a model name
  /// or a verification claim.
  String get analysisDetail {
    final predicted = booking.predictedLayout?.trim() ?? '';
    switch (source) {
      case AnalysisSource.none:
        return 'No analysis was recorded for this photo pair. '
            'Review the photos manually.';
      case AnalysisSource.mock:
        return predicted.isEmpty
            ? 'The stored analysis came from the simulated source, not a room '
                  'check. Review the photos manually.'
            : 'Suggested layout: $predicted — simulated, not a room check. '
                  'Review the photos manually.';
      case AnalysisSource.unknown:
        return 'No provenance was recorded for the stored analysis, so it is '
            'not shown as a result. Review the photos manually.';
      case AnalysisSource.external:
        return predicted.isEmpty
            ? 'An external analysis was recorded without a suggestion. '
                  'Review the photos manually.'
            : 'Suggested layout: $predicted — recorded from an external '
                  'analysis, not a verification. Confirm the room manually.';
    }
  }

  /// Why a pending record is not actionable yet (or that it is).
  String get evidenceMessage {
    if (booking.status != BookingStatus.approved) {
      return 'Only an approved request can be inspected.';
    }
    if (isDecided) return 'A decision is already recorded.';
    final before = booking.beforePhotoUrl?.trim() ?? '';
    final after = booking.afterPhotoUrl?.trim() ?? '';
    if (before.isEmpty || after.isEmpty) {
      return 'Awaiting evidence: both the before and after photos are needed.';
    }
    if (booking.provenEvidenceRevision == null) {
      return 'Awaiting evidence: the server has not confirmed this photo pair '
          'yet.';
    }
    final instant = now ?? CampusTime.currentInstant();
    final ended = CampusTime.hasReached(
      instant,
      CampusTime.formatCivil(booking.date),
      booking.endTime,
    );
    if (!ended) {
      return 'Awaiting the end of the booking before a decision.';
    }
    return 'Ready for review: both photos belong to one confirmed pair.';
  }
}
