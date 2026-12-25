import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/network/api_transport.dart';
import '../../core/helper/date_time_utils.dart';
import '../../feature/bookings/controllers/booking_history_controller.dart'
    show BookingHistoryRepository, BookingRecoveryRepository;
import '../../feature/bookings/controllers/booking_queue_controller.dart'
    show BookingQueueRepository;
import '../../feature/bookings/controllers/booking_review_controller.dart'
    show BookingReviewRepository;
import '../../feature/dashboard/controllers/admin_dashboard_controller.dart'
    show AdminDashboardRepository;
import '../../feature/bookings/controllers/booking_submission_repository.dart';
import '../../feature/bookings/data/models/booking.dart';
import '../services/booking_service.dart';
import '../services/submission_store.dart';
import 'session_repository.dart';

/// Event published after a confirmed booking change.
class BookingChange {
  const BookingChange({this.changed, this.createdId, this.removedId});

  /// Set when a booking was confirmed created, approved, rejected or inspected.
  final Booking? changed;

  /// Set when a booking was confirmed created (a new history row).
  final String? createdId;

  /// Set when a booking was confirmed removed.
  final String? removedId;
}

/// Single owner of the booking cache and every booking write.
///
/// Replaces the legacy store-held booking list: the collection, its local
/// cache (`sg_bookings`) and every mutation live here. Dependent projections
/// (quota, occupancy, dashboard counts) subscribe with [watch] so a confirmed
/// change invalidates them even while their screens are hidden.
///
/// It also owns the durable submission attempt: the exact submitted input and
/// its opaque `Idempotency-Key` are persisted through [SubmissionStore] before
/// the POST, so a timeout, an auth replay or a restart can retry the same
/// request with the same key. Nothing is ever submitted in the background.
class BookingRepository extends GetxController
    implements
        BookingHistoryRepository,
        BookingSubmissionRepository,
        BookingRecoveryRepository,
        BookingQueueRepository,
        AdminDashboardRepository,
        BookingReviewRepository {
  BookingRepository({BookingApi? api, SubmissionStore? submissions})
    : _apiOverride = api,
      _submissionStore = submissions;

  final BookingApi? _apiOverride;
  final SubmissionStore? _submissionStore;

  SubmissionStore get _submissions => _submissionStore ?? SubmissionStore();

  static BookingRepository? _instance;

  static BookingRepository get instance {
    if (Get.isRegistered<BookingRepository>()) {
      return Get.find<BookingRepository>();
    }
    final repository = _instance ??= BookingRepository();
    Get.put<BookingRepository>(repository, permanent: true);
    return repository;
  }

  BookingApi get _api => _apiOverride ?? Get.find<BookingApi>();

  bool get _remote => _api is RemoteApi;

  static const String _kBookings = 'sg_bookings';

  final List<Booking> _bookings = [];
  final List<void Function(BookingChange)> _watchers = [];

  /// Bumped on every confirmed change so stale server lists merge.
  int revision = 0;

  /// True once a server read confirmed the booking list.
  bool _confirmed = false;

  /// True when the last booking read failed.
  bool _failed = false;

  @override
  bool get bookingsConfirmed => _confirmed;

  @override
  bool get bookingsFailed => _failed;

  /// Bookings, newest first by creation (or activity date).
  @override
  List<Booking> get bookings {
    final list = List<Booking>.of(_bookings);
    list.sort((a, b) {
      final ad = a.createdAt ?? a.date;
      final bd = b.createdAt ?? b.date;
      return bd.compareTo(ad);
    });
    return List.unmodifiable(list);
  }

  /// Bookings owned by one student identity (NIM).
  List<Booking> bookingsForUser(String nim) =>
      bookings.where((b) => b.userNim == nim).toList();

  /// The booking with this ID, or null when unknown.
  @override
  Booking? byId(String id) {
    for (final b in _bookings) {
      if (b.id == id) return b;
    }
    return null;
  }

  int get pendingCount =>
      _bookings.where((b) => b.status == BookingStatus.pending).length;

  int get approvedTodayCount {
    final now = CampusTime.now();
    final today = CampusTime.civilDate(now);
    return _bookings.where((b) {
      return b.status == BookingStatus.approved &&
          CampusTime.formatCivil(b.date) == today;
    }).length;
  }

  /// Subscribes a dependent projection to confirmed booking changes.
  void watch(void Function(BookingChange) watcher) => _watchers.add(watcher);

  /// Adapts a plain listener to the history repository's change feed.
  @override
  VoidCallback listen(VoidCallback listener) {
    addListener(listener);
    return () => removeListener(listener);
  }

  void unwatch(void Function(BookingChange) watcher) =>
      _watchers.remove(watcher);

  void _publish(BookingChange change) {
    revision++;
    update();
    for (final watcher in List.of(_watchers)) {
      watcher(change);
    }
  }

  // ==========================================
  // PERSISTENCE
  // ==========================================

  static List<T>? _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((e) => fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return null;
    }
  }

  /// Loads the local cache written by [persist].
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _bookings
        ..clear()
        ..addAll(
          _decodeList(prefs.getString(_kBookings), Booking.fromJson) ?? [],
        );
    } catch (_) {}
    update();
  }

  /// Drops cached rows and the persisted key (session end).
  Future<void> clear() async {
    _bookings.clear();
    _confirmed = false;
    _failed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kBookings);
    } catch (_) {}
    update();
  }

  /// Clears memory without touching SharedPreferences (tests).
  void clearForTest() {
    _bookings.clear();
    _confirmed = false;
    _failed = false;
    _pending = null;
    update();
  }

  /// Writes the collection, guarded by the session generation.
  Future<void> persist({int? session}) async {
    final origin = session ?? SessionRepository.generation;
    final payload = jsonEncode(_bookings.map((b) => b.toJson()).toList());
    try {
      final p = await SharedPreferences.getInstance();
      if (!SessionRepository.isCurrent(origin)) return;
      await p.setString(_kBookings, payload);
    } catch (_) {
      // Local storage unavailable - skip.
    }
  }

  void _save() {
    unawaited(persist(session: SessionRepository.generation));
  }

  // ==========================================
  // READS
  // ==========================================

  /// Reloads the booking list; a failed read keeps the cache and marks it.
  @override
  Future<bool> refreshBookings() async {
    if (!SessionRepository.instance.isAuthenticatedWithServer) return false;
    final session = SessionRepository.generation;
    final since = revision;
    try {
      final list = await _api.getBookings();
      if (!SessionRepository.isCurrent(session)) return false;
      replaceFromServer(list, since: since);
      _confirmed = true;
      _failed = false;
      await persist(session: session);
      return true;
    } catch (_) {
      if (SessionRepository.isCurrent(session)) {
        _failed = true;
        update();
      }
      return false;
    }
  }

  /// Replaces the cache with a server list captured at [since].
  ///
  /// A confirmed write that landed while the list was in flight wins, so an
  /// older list never resurrects a stale row or drops an unrelated one.
  void replaceFromServer(List<Booking> list, {required int since}) {
    if (revision == since) {
      _bookings
        ..clear()
        ..addAll(list);
    } else {
      // Keep local rows that were confirmed after the read started, and adopt
      // the server row for everything else. Filtered reads never erase
      // unrelated records because the server list is the full set here.
      final merged = <Booking>[];
      for (final row in list) {
        merged.add(byId(row.id) ?? row);
      }
      for (final local in _bookings) {
        if (!merged.any((m) => m.id == local.id)) merged.add(local);
      }
      _bookings
        ..clear()
        ..addAll(merged);
    }
    update();
  }

  /// Replaces one row by ID, including cleared nulls.
  void _replaceById(Booking updated) {
    final index = _bookings.indexWhere((b) => b.id == updated.id);
    if (index == -1) return;
    _bookings[index] = updated;
    _publish(BookingChange(changed: updated));
    _save();
  }

  // ==========================================
  // WRITES
  // ==========================================

  /// Stores a locally confirmed booking (tests and the offline seed).
  void addBooking(Booking booking) {
    _bookings.insert(0, booking);
    _publish(BookingChange(changed: booking, createdId: booking.id));
    _save();
  }

  /// Submits a new request; only a confirmed server row becomes history.
  ///
  /// No unsent local booking exists: a refusal or lost reply propagates and
  /// the form keeps its draft. The exact input and its opaque key are
  /// persisted before the POST, so an explicit retry ([sendSubmission]) or a
  /// restart can send the same request with the same key.
  Future<Booking> submitBooking({
    required String roomId,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      throw ApiException(
        'A confirmed server session is required to submit a booking',
        kind: ApiErrorKind.offline,
      );
    }
    final attempt = await beginSubmission(
      SubmissionInput(
        roomId: roomId,
        date: CampusTime.formatCivil(date),
        startTime: startTime,
        endTime: endTime,
        purpose: purpose.trim(),
      ),
    );
    return sendSubmission(attempt);
  }

  // ==========================================
  // DURABLE SUBMISSION ATTEMPT
  // ==========================================

  PendingSubmission? _pending;

  /// The unresolved attempt for the signed-in identity on this API host.
  @override
  PendingSubmission? get pendingSubmission {
    final pending = _pending;
    if (pending == null) return null;
    if (!pending.belongsTo(
      identity: _identity,
      baseUrl: _submissions.baseUrl,
    )) {
      return null;
    }
    return pending;
  }

  /// The signed-in identity (NIM for a student, account identity for an admin).
  String get _identity => SessionRepository.instance.displayIdentity;

  /// Reads the durable attempt for the signed-in identity (app restart).
  ///
  /// A record written by another account or for another API host is never
  /// adopted, so no foreign draft is ever read or sent.
  @override
  Future<PendingSubmission?> loadPendingSubmission() async {
    final record = await _submissions.read(identity: _identity);
    _pending = record;
    update();
    return record;
  }

  /// Persists an attempt before the POST.
  ///
  /// Re-submitting the identical draft reuses the pending key so a double tap
  /// cannot create a second booking; any changed input is a new intentional
  /// submission and gets a fresh key.
  @override
  Future<PendingSubmission> beginSubmission(SubmissionInput input) async {
    final identity = _identity;
    final current = await _submissions.read(identity: identity);
    if (current != null && current.input.matches(input)) {
      _pending = current;
      update();
      return current;
    }
    final record = await _submissions.begin(identity: identity, input: input);
    _pending = record;
    update();
    return record;
  }

  /// Sends [attempt] with its original key and exact stored input.
  ///
  /// Clears the stored attempt only once it is resolved: a confirmed booking,
  /// or a definite refusal (400/401/403/409) that committed nothing under the
  /// key. A timeout, an outage or a malformed reply keeps the attempt so an
  /// explicit retry reuses the same key.
  @override
  Future<Booking> sendSubmission(PendingSubmission attempt) async {
    final session = SessionRepository.generation;
    final date = attempt.civilDate;
    if (date == null) {
      await discardSubmission();
      throw ApiException(
        'The stored submission has an invalid date',
        kind: ApiErrorKind.validation,
      );
    }
    try {
      final created = await _api.createBooking(
        roomId: attempt.roomId,
        date: date,
        startTime: attempt.startTime,
        endTime: attempt.endTime,
        purpose: attempt.purpose,
        idempotencyKey: attempt.key,
      );
      if (!SessionRepository.isCurrent(session)) {
        throw const SessionSuperseded();
      }
      // A retry of a committed attempt returns the original row; never insert
      // the same ID twice.
      if (byId(created.id) == null) {
        _bookings.insert(0, created);
      }
      await _submissions.clear(identity: attempt.identity, key: attempt.key);
      if (pendingSubmission?.key == attempt.key) _pending = null;
      _publish(BookingChange(changed: created, createdId: created.id));
      _save();
      SessionRepository.instance.refreshProfile().catchError((_) {});
      return created;
    } on ApiException catch (error) {
      if (SessionRepository.isCurrent(session) && _isDefiniteRefusal(error)) {
        // Nothing was committed under this key, so the attempt is resolved as
        // a refusal and a later intentional submission gets a fresh key.
        await _submissions.clear(identity: attempt.identity, key: attempt.key);
        if (pendingSubmission?.key == attempt.key) _pending = null;
        update();
      }
      rethrow;
    }
  }

  /// Clears the stored attempt when the user abandons an unresolved draft.
  @override
  Future<void> discardSubmission() async {
    final pending = _pending;
    _pending = null;
    update();
    if (pending == null) return;
    await _submissions.clear(identity: pending.identity, key: pending.key);
  }

  /// A refusal that proves the request committed nothing under its key.
  ///
  /// A timeout, an offline failure, a 5xx or a malformed reply is ambiguous
  /// and keeps the attempt; only a validation, auth or conflict refusal is
  /// definite (the server resolves a committed key match before any of these
  /// checks, so a 400/401/403/409 can never describe an existing booking).
  static bool _isDefiniteRefusal(ApiException error) =>
      error.kind == ApiErrorKind.validation ||
      error.kind == ApiErrorKind.authentication ||
      error.kind == ApiErrorKind.forbidden ||
      error.kind == ApiErrorKind.conflict;

  /// Approves a pending booking after the server confirms it.
  @override
  Future<void> approveBooking(String bookingId) async {
    final current = byId(bookingId);
    if (current == null || current.status != BookingStatus.pending) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceById(
        current.copyWith(status: BookingStatus.approved, rejectionReason: null),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _api.approveBooking(bookingId);
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      saved = await _reconcile(bookingId, session);
      if (saved == null) rethrow;
      if (saved.status != BookingStatus.approved) {
        throw ApiException(
          'Booking $bookingId was not approved',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceById(saved);
  }

  /// Rejects a pending booking with a trimmed, nonblank reason.
  @override
  Future<void> rejectBooking(String bookingId, String reason) async {
    final current = byId(bookingId);
    if (current == null || current.status != BookingStatus.pending) return;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw ApiException(
        'A rejection reason is required',
        kind: ApiErrorKind.validation,
      );
    }
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceById(
        current.copyWith(
          status: BookingStatus.rejected,
          rejectionReason: cleanReason,
        ),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _api.rejectBooking(bookingId, cleanReason);
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      saved = await _reconcile(bookingId, session);
      if (saved == null) rethrow;
      if (saved.status != BookingStatus.rejected ||
          saved.rejectionReason != cleanReason) {
        throw ApiException(
          'Booking $bookingId was not rejected as requested',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceById(saved);
  }

  /// Updates the before/after photo references after the server confirms it.
  ///
  /// Keeps nullable fields as sent: a cleared photo stays cleared, and a
  /// confirmed row replaces the local one by ID.
  Future<void> updatePhotos(
    String bookingId, {
    String? beforePhotoUrl,
    String? afterPhotoUrl,
    String? predictedLayout,
    double? cvConfidence,
  }) async {
    final current = byId(bookingId);
    if (current == null) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceById(
        current.copyWith(
          beforePhotoUrl: beforePhotoUrl ?? current.beforePhotoUrl,
          afterPhotoUrl: afterPhotoUrl ?? current.afterPhotoUrl,
          predictedLayout: predictedLayout ?? current.predictedLayout,
          cvConfidence: cvConfidence ?? current.cvConfidence,
        ),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _api.updateBookingPhotos(
        bookingId,
        beforePhotoUrl: beforePhotoUrl,
        afterPhotoUrl: afterPhotoUrl,
      );
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      saved = await _reconcile(bookingId, session);
      if (saved == null) rethrow;
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceById(saved);
  }

  /// Records an inspection decision after the server confirms it.
  Future<void> inspectBooking(
    String bookingId,
    String inspectionStatus, {
    String? notes,
  }) async {
    final current = byId(bookingId);
    if (current == null) return;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      _replaceById(
        current.copyWith(
          inspectionStatus: inspectionStatus,
          inspectionNotes: notes,
        ),
      );
      return;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _api.inspectBooking(
        bookingId,
        inspectionStatus: inspectionStatus,
        inspectionNotes: notes,
      );
    } on SessionSuperseded {
      return;
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      saved = await _reconcile(bookingId, session);
      if (saved == null) rethrow;
      if (saved.inspectionStatus != inspectionStatus) {
        throw ApiException(
          'Inspection for $bookingId was not recorded',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) return;
    _replaceById(saved);
  }

  /// Records an inspection decision bound to the evidence the admin displayed.
  ///
  /// [evidenceRevision] is the exact revision of the displayed pair, never the
  /// newest repository value: a revision that no longer matches the server's
  /// pair is a 409, and the decision is refused instead of silently rebinding
  /// to newer photos. A missing, blank or malformed identity is refused before
  /// any request, so no unversioned decision can be sent from this path.
  ///
  /// Returns the confirmed booking, or the reread row when a lost response
  /// reconciled to an already-recorded decision.
  Future<Booking> inspectWithEvidence(
    String bookingId,
    String inspectionStatus, {
    required String evidenceRevision,
    String? notes,
  }) async {
    final current = byId(bookingId);
    if (current == null) {
      throw ApiException(
        'Booking $bookingId is not in the confirmed list',
        kind: ApiErrorKind.notFound,
      );
    }
    final revision = evidenceRevision.trim();
    if (revision.isEmpty) {
      throw ApiException(
        'An evidence revision is required for inspection decisions',
        kind: ApiErrorKind.validation,
      );
    }
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      final offline = current.copyWith(
        inspectionStatus: inspectionStatus,
        inspectionNotes: notes,
      );
      _replaceById(offline);
      return offline;
    }
    final session = SessionRepository.generation;
    Booking? saved;
    try {
      saved = await _api.inspectBookingWithEvidence(
        bookingId,
        inspectionStatus: inspectionStatus,
        inspectionNotes: notes,
        evidenceRevision: revision,
      );
    } on SessionSuperseded {
      throw const SessionSuperseded();
    } on ApiException catch (error) {
      if (_isWriteRefusal(error)) rethrow;
      saved = await _reconcile(bookingId, session);
      if (saved == null) rethrow;
      if (saved.inspectionStatus != inspectionStatus) {
        throw ApiException(
          'Inspection for $bookingId was not recorded',
          kind: ApiErrorKind.conflict,
        );
      }
    }
    if (!SessionRepository.isCurrent(session)) throw const SessionSuperseded();
    _replaceById(saved);
    return saved;
  }

  /// Rereads one booking by ID from the server (the detail snapshot).
  ///
  /// The mapped object carries both photo URLs and the evidence revision from
  /// one server snapshot, exactly like the list. Nothing is invented: when the
  /// read fails or the adapter is offline the local row is returned unchanged.
  Future<Booking?> rereadBooking(String bookingId) async {
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      return byId(bookingId);
    }
    final session = SessionRepository.generation;
    try {
      final row = await _api.getBooking(bookingId);
      if (!SessionRepository.isCurrent(session)) return null;
      if (byId(row.id) != null) _replaceById(row);
      return row;
    } catch (_) {
      if (!SessionRepository.isCurrent(session)) return null;
      return byId(bookingId);
    }
  }

  /// Rereads one booking by ID after a lost response.
  Future<Booking?> _reconcile(String bookingId, int session) async {
    try {
      final rows = await _api.getBookings();
      if (!SessionRepository.isCurrent(session)) return null;
      for (final row in rows) {
        if (row.id == bookingId) return row;
      }
    } catch (_) {}
    return null;
  }

  static bool _isWriteRefusal(ApiException error) =>
      error.kind == ApiErrorKind.conflict ||
      error.kind == ApiErrorKind.validation ||
      error.kind == ApiErrorKind.authentication ||
      error.kind == ApiErrorKind.forbidden;
}
