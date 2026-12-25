import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/network/api_transport.dart';
import '../../core/helper/date_time_utils.dart';
import '../../feature/bookings/controllers/booking_history_controller.dart'
    show BookingHistoryRepository;
import '../../feature/bookings/data/models/booking.dart';
import '../../feature/rooms/data/models/room.dart';
import '../services/booking_service.dart';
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
class BookingRepository extends GetxController
    implements BookingHistoryRepository {
  BookingRepository({BookingApi? api}) : _apiOverride = api;

  final BookingApi? _apiOverride;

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
  /// the form keeps its draft. Repeat creates on an ambiguous outcome are
  /// blocked by the form until durable retry is wired.
  Future<Booking> submitBooking({
    required Room room,
    required DateTime date,
    required String startTime,
    required String endTime,
    required String purpose,
  }) async {
    final session = SessionRepository.generation;
    if (!(SessionRepository.instance.isAuthenticatedWithServer && _remote)) {
      throw ApiException(
        'A confirmed server session is required to submit a booking',
        kind: ApiErrorKind.offline,
      );
    }
    final created = await _api.createBooking(
      roomId: room.id,
      date: date,
      startTime: startTime,
      endTime: endTime,
      purpose: purpose,
    );
    if (!SessionRepository.isCurrent(session)) {
      throw const SessionSuperseded();
    }
    _bookings.insert(0, created);
    _publish(BookingChange(changed: created, createdId: created.id));
    _save();
    SessionRepository.instance.refreshProfile().catchError((_) {});
    return created;
  }

  /// Approves a pending booking after the server confirms it.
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
