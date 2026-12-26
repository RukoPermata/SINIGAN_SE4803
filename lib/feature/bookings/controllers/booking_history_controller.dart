import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../config/network/api_transport.dart';
import '../../../data/repositories/booking_repository.dart';
import '../../../data/services/submission_store.dart';
import '../../../data/repositories/session_repository.dart';
import '../data/models/booking.dart';

/// The confirmed booking cache and reads the student history needs.
abstract interface class BookingHistoryRepository {
  List<Booking> get bookings;
  bool get bookingsConfirmed;
  bool get bookingsFailed;
  VoidCallback listen(VoidCallback listener);
  Future<bool> refreshBookings();
}

/// The unresolved submission attempt history can offer to recover.
///
/// Recovery is always explicit: it re-sends the *stored* input with the
/// *same* opaque key, so a lost reply becomes one booking instead of two. It
/// is offered even when the list is empty or the room no longer accepts new
/// bookings, and it never issues a new request on its own.
abstract interface class BookingRecoveryRepository {
  PendingSubmission? get pendingSubmission;
  Future<PendingSubmission?> loadPendingSubmission();
  Future<Booking> sendSubmission(PendingSubmission attempt);
  Future<void> discardSubmission();
}

/// What the student history should show right now.
enum BookingHistoryState {
  /// Confirmed entries (possibly empty after filtering).
  ready,

  /// Confirmed empty history: the student has no bookings.
  empty,

  /// Unconfirmed cache: entries may be old until a read succeeds.
  stale,

  /// Read failed with no confirmed entries.
  failed,
}

/// ViewModel for the student booking history (FR-08, FR-15).
///
/// Observes only the signed-in account: the visible rows are the confirmed
/// bookings whose NIM matches the session identity. The status filter is
/// preserved across refresh, and a failed or empty read still allows refresh
/// without losing confirmed entries.
///
/// It also surfaces the signed-in account's unresolved submission attempt as
/// an explicit recovery action: the same stored input is re-sent with its
/// original key, so a lost reply can be reconciled from history without
/// opening the form again — even when the list is empty or the room is now
/// inactive. Recovery never runs automatically.
class BookingHistoryController extends GetxController with ReactiveRevision {
  BookingHistoryController({
    BookingHistoryRepository? repository,
    BookingRecoveryRepository? recovery,
    String Function()? readIdentity,
  }) : _repository = repository ?? BookingRepository.instance,
       _recovery = recovery ?? _defaultRecovery(repository),
       _readIdentity = readIdentity ?? _sessionIdentity;

  static BookingRecoveryRepository? _defaultRecovery(
    BookingHistoryRepository? repository,
  ) {
    if (repository == null) return BookingRepository.instance;
    if (repository is BookingRecoveryRepository) {
      return repository as BookingRecoveryRepository;
    }
    // A history-only fake has no durable attempt to offer.
    return null;
  }

  final BookingHistoryRepository _repository;
  final BookingRecoveryRepository? _recovery;
  final String Function() _readIdentity;

  static const String allFilter = 'All';
  static const List<String> filters = [
    allFilter,
    'Pending',
    'Approved',
    'Rejected',
  ];

  final RxString _filter = allFilter.obs;
  String get filter => _filter.value;

  static String _sessionIdentity() =>
      SessionRepository.instance.currentUser?.identityNumber ?? '';

  /// The signed-in identity (NIM) whose history is shown.
  String get identity => _readIdentity();

  /// The signed-in user's confirmed bookings, newest first.
  List<Booking> get allBookings {
    final nim = identity;
    if (nim.isEmpty) return const [];
    final rows = _repository.bookings.where((b) => b.userNim == nim).toList()
      ..sort((a, b) {
        final ad = a.createdAt ?? a.date;
        final bd = b.createdAt ?? b.date;
        return bd.compareTo(ad);
      });
    return rows;
  }

  /// Bookings matching the selected status label.
  List<Booking> get bookings {
    final all = allBookings;
    if (_filter.value == allFilter) return all;
    return all
        .where((booking) => booking.status.label == _filter.value)
        .toList();
  }

  bool get isEmpty => bookings.isEmpty;

  /// True when the last read failed while confirmed entries are shown.
  bool get refreshFailed =>
      _repository.bookingsFailed && _repository.bookingsConfirmed;

  BookingHistoryState get state {
    final hasRows = allBookings.isNotEmpty;
    if (hasRows) {
      return _repository.bookingsConfirmed
          ? BookingHistoryState.ready
          : BookingHistoryState.stale;
    }
    if (_repository.bookingsFailed) return BookingHistoryState.failed;
    if (!_repository.bookingsConfirmed) return BookingHistoryState.stale;
    return BookingHistoryState.empty;
  }

  /// Re-reads the history; keeps confirmed entries and the filter on failure.
  ///
  /// Named [reload] (not `refresh`) so it never shadows the GetX notifier's
  /// internal `refresh()`, which `update()` depends on.
  Future<void> reload() async {
    await _repository.refreshBookings();
  }

  // ==========================================
  // UNRESOLVED SUBMISSION RECOVERY
  // ==========================================

  /// The unresolved attempt belonging to the signed-in account, or null.
  ///
  /// A record stored for another account or API host is never offered, so no
  /// foreign draft is ever read or re-sent from history.
  PendingSubmission? get pendingSubmission {
    final pending = _recovery?.pendingSubmission;
    if (pending == null) return null;
    final nim = identity;
    if (nim.isEmpty || pending.identity != nim) return null;
    return pending;
  }

  /// True when an explicit same-key recovery can be offered.
  bool get hasPendingSubmission => pendingSubmission != null;

  final RxBool _recovering = false.obs;

  /// True while the recovery request is awaiting the server.
  bool get isRecovering => _recovering.value;

  /// Message of the last failed recovery attempt, if any.
  final RxnString _recoveryError = RxnString();

  String? get recoveryError => _recoveryError.value;

  /// Loads the durable attempt for the signed-in account (app restart).
  ///
  /// Reads only; it never sends anything.
  Future<void> loadPending() async {
    await _recovery?.loadPendingSubmission();
    update();
  }

  /// Re-sends the stored attempt with its original key and exact input.
  ///
  /// Returns the confirmed booking, or null when nothing could be recovered.
  /// A repeat tap while a recovery is in flight is ignored. A timeout or
  /// outage keeps the stored attempt so a later retry reuses the same key.
  Future<Booking?> recoverPending() async {
    if (_recovering.value) return null;
    final store = _recovery;
    final pending = pendingSubmission;
    if (store == null || pending == null) return null;
    _recovering.value = true;
    _recoveryError.value = null;
    try {
      return await store.sendSubmission(pending);
    } on ApiException catch (error) {
      _recoveryError.value = error.toString();
      return null;
    } catch (error) {
      _recoveryError.value = error.toString();
      return null;
    } finally {
      _recovering.value = false;
    }
  }

  /// Abandons the stored attempt so a later draft gets a fresh key.
  Future<void> discardPending() async {
    if (_recovering.value) return;
    await _recovery?.discardSubmission();
    _recoveryError.value = null;
  }

  void setFilter(String value) {
    if (_filter.value == value) return;
    _filter.value = value;
  }

  VoidCallback? _unsubscribe;
  VoidCallback? _unsubscribeAuth;

  @override
  void onInit() {
    super.onInit();
    _unsubscribe = _repository.listen(update);
    if (_readIdentity == _sessionIdentity) {
      _unsubscribeAuth = SessionRepository.instance.addListener(update);
    }
    // Read-only: adopt a stored attempt written before an app restart, so the
    // recovery action is offered without opening the form. Nothing is sent.
    _recovery?.loadPendingSubmission().then((_) {
      update();
    }, onError: (_) {});
  }

  @override
  void onClose() {
    _unsubscribe?.call();
    _unsubscribeAuth?.call();
    super.onClose();
  }
}
