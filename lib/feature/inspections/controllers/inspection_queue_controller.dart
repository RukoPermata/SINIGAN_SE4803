import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../core/helper/date_time_utils.dart';
import '../../../data/repositories/session_repository.dart';
import '../../bookings/data/models/booking.dart';
import '../../rooms/data/models/room.dart';
import 'inspection_presentation.dart';

/// The confirmed booking and room records the inspection queue reads.
///
/// Both are the single owners' caches: the queue never keeps a local copy of a
/// row or a local completion set, so a confirmed decision or a changed room
/// target is visible on the next build and a stale snapshot can never mark an
/// inspection complete.
abstract interface class InspectionQueueRepository {
  List<Booking> get bookings;
  bool get bookingsConfirmed;
  bool get bookingsFailed;
  Room? roomFor(String roomId);
  VoidCallback listen(VoidCallback listener);
  Future<bool> refreshBookings();
}

/// The four distinct states the inspection queue shows, in tab order.
///
/// [waiting] and [actionable] are both pending inspections: only an actionable
/// one has a proven photo pair for a first decision. [verified] and [flagged]
/// are persisted human decisions and are never merged or counted together.
enum InspectionQueueSection {
  waiting('Waiting', 'Waiting for evidence'),
  actionable('Needs Verification', 'Ready for review'),
  verified('Verified', 'Verified by an admin'),
  flagged('Flagged', 'Flagged for rearrangement');

  const InspectionQueueSection(this.tabLabel, this.description);

  /// Label of the section's tab.
  final String tabLabel;

  /// One-line description of what the section lists.
  final String description;
}

/// What the inspection queue should show right now.
enum InspectionQueueState {
  /// Confirmed rows (possibly none after filtering).
  ready,

  /// Confirmed and genuinely empty: no booking exists yet.
  empty,

  /// Unconfirmed cache: rows may be old until a read succeeds.
  stale,

  /// The read failed and nothing is confirmed.
  failed,
}

/// ViewModel for the admin inspection queue (FR-15, FR-16, FR-17, FR-18).
///
/// Projects the confirmed booking owner into four separate lists — waiting for
/// evidence, ready for a first decision, verified and flagged — and hands each
/// row's real room target to the card. It holds no local completion set and no
/// guessed score: a record is complete only when the persisted inspection
/// status says so, and the role guard keeps the queue admin-only.
class InspectionQueueController extends GetxController with ReactiveRevision {
  InspectionQueueController({
    required this.repository,
    bool Function()? readIsAdmin,
    DateTime Function()? clock,
  }) : _readIsAdmin = readIsAdmin ?? _sessionIsAdmin,
       _clock = clock ?? CampusTime.currentInstant;

  /// The confirmed booking and room owners this queue projects.
  final InspectionQueueRepository repository;

  final bool Function() _readIsAdmin;
  final DateTime Function() _clock;

  /// True when the signed-in account may see the queue.
  bool get canView => _readIsAdmin();

  /// Every confirmed row, newest booking activity first.
  ///
  /// Re-derived on every read from the repository, so a row replaced by a
  /// decision is never shown from an older snapshot.
  List<Booking> get allBookings {
    if (!canView) return const [];
    final rows = List<Booking>.of(repository.bookings);
    rows.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return a.id.compareTo(b.id);
    });
    return rows;
  }

  /// Presentation for one row, carrying the real room target (or unknown).
  InspectionPresentation presentationFor(Booking booking) {
    final room = repository.roomFor(booking.roomId);
    return InspectionPresentation.from(
      booking,
      targetLayout: room?.targetLayout,
      now: _clock(),
    );
  }

  List<InspectionPresentation> _inSection(InspectionQueueSection section) {
    return [
      for (final booking in allBookings)
        if (_sectionOf(booking) == section) presentationFor(booking),
    ];
  }

  InspectionQueueSection _sectionOf(Booking booking) {
    switch (booking.inspectionStatus) {
      case 'verified':
        return InspectionQueueSection.verified;
      case 'flagged':
        return InspectionQueueSection.flagged;
      default:
        return InspectionPresentation.isActionable(booking, now: _clock())
            ? InspectionQueueSection.actionable
            : InspectionQueueSection.waiting;
    }
  }

  /// Pending inspections that still wait for usable evidence.
  List<InspectionPresentation> get waiting =>
      _inSection(InspectionQueueSection.waiting);

  /// Approved, ended bookings whose pair is confirmed and still pending.
  List<InspectionPresentation> get actionable =>
      _inSection(InspectionQueueSection.actionable);

  /// Persisted verified decisions, including legacy rows without identity.
  List<InspectionPresentation> get verified =>
      _inSection(InspectionQueueSection.verified);

  /// Persisted flagged decisions, never counted as verified.
  List<InspectionPresentation> get flagged =>
      _inSection(InspectionQueueSection.flagged);

  /// The rows of one section, in display order.
  List<InspectionPresentation> section(InspectionQueueSection section) =>
      _inSection(section);

  /// Count of one section, for its tab label.
  int countOf(InspectionQueueSection section) => _inSection(section).length;

  /// True when no booking exists at all.
  bool get isEmpty => allBookings.isEmpty;

  /// True when the last read failed while confirmed rows are shown.
  bool get refreshFailed =>
      repository.bookingsFailed && repository.bookingsConfirmed;

  InspectionQueueState get state {
    if (!canView) return InspectionQueueState.empty;
    if (allBookings.isNotEmpty) {
      return repository.bookingsConfirmed
          ? InspectionQueueState.ready
          : InspectionQueueState.stale;
    }
    if (repository.bookingsFailed) return InspectionQueueState.failed;
    if (!repository.bookingsConfirmed) return InspectionQueueState.stale;
    return InspectionQueueState.empty;
  }

  /// Re-reads the queue; keeps the confirmed rows on failure.
  ///
  /// Named [reload] (not `refresh`) so it never shadows the GetX notifier's
  /// internal `refresh()`, which `update()` depends on.
  Future<void> reload() async {
    if (!canView) return;
    await repository.refreshBookings();
  }

  static bool _sessionIsAdmin() => SessionRepository.instance.isAdmin;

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
