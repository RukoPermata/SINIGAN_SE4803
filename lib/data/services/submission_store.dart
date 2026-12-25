import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/api_constants.dart';
import '../../core/helper/date_time_utils.dart';

/// The exact input of one submitted booking draft.
///
/// Retried verbatim: a retry never edits the room, day, times or purpose of an
/// unresolved attempt, because the API rejects a key reused with different
/// input (409) and would otherwise create a second booking.
class SubmissionInput {
  const SubmissionInput({
    required this.roomId,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.purpose,
  });

  final String roomId;

  /// Civil `YYYY-MM-DD` in Asia/Jakarta.
  final String date;
  final String startTime;
  final String endTime;
  final String purpose;

  /// True when both inputs are byte-identical, so a retry is the same request.
  bool matches(SubmissionInput other) =>
      roomId == other.roomId &&
      date == other.date &&
      startTime == other.startTime &&
      endTime == other.endTime &&
      purpose == other.purpose;

  Map<String, dynamic> toJson() => {
    'roomId': roomId,
    'date': date,
    'startTime': startTime,
    'endTime': endTime,
    'purpose': purpose,
  };

  static SubmissionInput? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final roomId = raw['roomId'];
    final date = raw['date'];
    final startTime = raw['startTime'];
    final endTime = raw['endTime'];
    final purpose = raw['purpose'];
    if (roomId is! String ||
        roomId.isEmpty ||
        date is! String ||
        !CampusTime.isValidCivilDate(date) ||
        startTime is! String ||
        endTime is! String ||
        purpose is! String) {
      return null;
    }
    return SubmissionInput(
      roomId: roomId,
      date: date,
      startTime: startTime,
      endTime: endTime,
      purpose: purpose,
    );
  }
}

/// One unresolved submission attempt: its opaque key, its exact input and the
/// account/API pair it belongs to.
class PendingSubmission {
  const PendingSubmission({
    required this.key,
    required this.identity,
    required this.baseUrl,
    required this.input,
  });

  /// Opaque `Idempotency-Key` sent with the request.
  final String key;

  /// The signed-in identity (NIM or admin identity) that owns the attempt.
  final String identity;

  /// The API base URL the attempt was sent to.
  final String baseUrl;

  final SubmissionInput input;

  String get roomId => input.roomId;
  String get date => input.date;
  String get startTime => input.startTime;
  String get endTime => input.endTime;
  String get purpose => input.purpose;

  /// Civil day as a zone-free [DateTime] for re-sending the same request.
  DateTime? get civilDate => CampusTime.parseCivilDate(input.date);

  bool belongsTo({required String identity, required String baseUrl}) =>
      this.identity == identity && this.baseUrl == baseUrl;

  Map<String, dynamic> toJson() => {
    'key': key,
    'identity': identity,
    'baseUrl': baseUrl,
    'input': input.toJson(),
  };

  static PendingSubmission? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final key = raw['key'];
    final identity = raw['identity'];
    final baseUrl = raw['baseUrl'];
    final input = SubmissionInput.fromJson(raw['input']);
    if (key is! String ||
        key.isEmpty ||
        identity is! String ||
        identity.isEmpty ||
        baseUrl is! String ||
        baseUrl.isEmpty ||
        input == null) {
      return null;
    }
    return PendingSubmission(
      key: key,
      identity: identity,
      baseUrl: baseUrl,
      input: input,
    );
  }
}

/// Durable store for one unresolved booking submission per (user, API) pair.
///
/// The exact input and its opaque key are written *before* the POST and kept
/// until the attempt is resolved, so a timeout, an auth replay or an app
/// restart can retry the same request with the same key. Records are scoped by
/// the signed-in identity and the API base URL: a foreign record is never read
/// and never sent, and a new host always starts with a fresh key.
class SubmissionStore {
  SubmissionStore({String? baseUrl, Random? random})
    : _baseUrl = baseUrl ?? ApiConstants.baseUrl,
      _random = random ?? Random.secure();

  final String _baseUrl;
  final Random _random;

  static const String _prefix = 'sg_submission_';

  /// The API base URL these records belong to.
  String get baseUrl => _baseUrl;

  /// Storage key for one identity on this API host.
  String _keyFor(String identity) =>
      '$_prefix${Uri.encodeComponent(_baseUrl)}::${Uri.encodeComponent(identity)}';

  /// A fresh opaque key for one intentional submission.
  String newKey() {
    final buffer = StringBuffer('sub-');
    for (var i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Reads the unresolved attempt for [identity] on this API host, or null.
  Future<PendingSubmission?> read({required String identity}) async {
    if (identity.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyFor(identity));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      final record = PendingSubmission.fromJson(decoded);
      if (record == null) {
        await prefs.remove(_keyFor(identity));
        return null;
      }
      // A record written for another account or host is never returned.
      if (!record.belongsTo(identity: identity, baseUrl: _baseUrl)) {
        await prefs.remove(_keyFor(identity));
        return null;
      }
      return record;
    } catch (_) {
      return null;
    }
  }

  /// Persists a new attempt (fresh key + exact input) before the POST runs.
  Future<PendingSubmission> begin({
    required String identity,
    required SubmissionInput input,
  }) async {
    final record = PendingSubmission(
      key: newKey(),
      identity: identity,
      baseUrl: _baseUrl,
      input: input,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyFor(identity), jsonEncode(record.toJson()));
    } catch (_) {
      // Local storage unavailable: the in-memory attempt still holds the key
      // for this session's retry.
    }
    return record;
  }

  /// Clears the stored attempt once it is resolved.
  ///
  /// When [key] is given, only the matching attempt is removed, so a resolved
  /// retry never clears a newer attempt written meanwhile.
  Future<void> clear({required String identity, String? key}) async {
    if (identity.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final storageKey = _keyFor(identity);
      if (key != null) {
        final raw = prefs.getString(storageKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic> && decoded['key'] != key) {
            return;
          }
        }
      }
      await prefs.remove(storageKey);
    } catch (_) {}
  }
}
