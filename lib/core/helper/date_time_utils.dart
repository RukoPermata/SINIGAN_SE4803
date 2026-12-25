import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Utilitas sederhana untuk memformat tanggal dan waktu ke dalam format yang rapi.
class DateTimeUtils {
  DateTimeUtils._();

  /// Format tanggal singkat, contoh: 29 Okt 2026
  static String formatDate(DateTime date) {
    try {
      return DateFormat('dd MMM yyyy', 'id_ID').format(date);
    } catch (_) {
      return DateFormat('dd MMM yyyy').format(date);
    }
  }

  /// Format tanggal lengkap, contoh: Kamis, 29 Oktober 2026
  static String formatDateLong(DateTime date) {
    try {
      return DateFormat('EEEE, dd MMMM yyyy', 'id_ID').format(date);
    } catch (_) {
      return DateFormat('EEEE, dd MMMM yyyy').format(date);
    }
  }

  /// Format jam dari TimeOfDay, contoh: 09:30
  static String formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  /// Format tanggal dan waktu, contoh: 29 Okt 2026, 09:30
  static String formatDateTime(DateTime dateTime) {
    try {
      return DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(dateTime);
    } catch (_) {
      return DateFormat('dd MMM yyyy, HH:mm').format(dateTime);
    }
  }
}

/// Pure campus clock rules for Asia/Jakarta (WIB, UTC+07:00).
///
/// Civil dates are valid `YYYY-MM-DD` strings; instants are only used for
/// "now" and audit timestamps. Tests inject a fixed instant through [now].
class CampusTime {
  CampusTime._();

  static const Duration wibOffset = Duration(hours: 7);

  /// Injectable current instant. Tests replace this.
  static DateTime Function() now = DateTime.now;

  /// Reads the injectable clock; use instead of `DateTime.now()` directly.
  static DateTime currentInstant() => now();

  /// Restores the real device clock.
  static void resetClock() => now = DateTime.now;

  /// Fixes the clock at [instant] (tests only).
  static void fixedClock(DateTime instant) => now = () => instant;

  /// Current instant as a WIB wall-clock value, independent of device zone.
  static DateTime wibNow() => now().toUtc().add(wibOffset);

  /// WIB civil date of an instant, as `YYYY-MM-DD`.
  static String civilDate(DateTime instant) =>
      _formatCivil(instant.toUtc().add(wibOffset));

  /// Today's civil date in WIB.
  static String today() => civilDate(now());

  /// WIB weekday of an instant: Monday 1 through Sunday 7.
  static int dayOfWeek(DateTime instant) =>
      instant.toUtc().add(wibOffset).weekday;

  /// Today's WIB weekday.
  static int todayWeekday() => dayOfWeek(now());

  /// Inclusive WIB month bounds containing the instant.
  static ({String start, String end}) monthBounds(DateTime instant) {
    final wib = instant.toUtc().add(wibOffset);
    final start = DateTime.utc(wib.year, wib.month, 1);
    final end = DateTime.utc(wib.year, wib.month + 1, 0);
    return (start: _formatCivil(start), end: _formatCivil(end));
  }

  /// Whether [value] is a real calendar date in strict `YYYY-MM-DD` form.
  static bool isValidCivilDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parts = value.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    if (month < 1 || month > 12 || day < 1) return false;
    final date = DateTime.utc(year, month, day);
    return date.year == year && date.month == month && date.day == day;
  }

  /// Parses `YYYY-MM-DD` into a local civil [DateTime] (no zone conversion).
  static DateTime? parseCivilDate(String value) {
    if (!isValidCivilDate(value)) return null;
    final parts = value.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  /// Formats a civil date as `YYYY-MM-DD`.
  static String formatCivil(DateTime date) => _formatCivil(date);

  /// Parses a 24-hour `HH:mm` into minutes since midnight, or null if invalid.
  static int? parseTimeMinutes(String value) {
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(value);
    if (match == null) return null;
    return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  }

  /// Same-day half-open interval `[start, end)` requires start before end.
  static bool isValidInterval(String start, String end) {
    final startMin = parseTimeMinutes(start);
    final endMin = parseTimeMinutes(end);
    return startMin != null && endMin != null && startMin < endMin;
  }

  /// Half-open interval overlap: `[startA, endA)` vs `[startB, endB)`.
  static bool rangesOverlap(int startA, int endA, int startB, int endB) =>
      startA < endB && startB < endA;

  /// Whether [instant] has reached the WIB start of a civil date + time.
  static bool hasReached(DateTime instant, String date, String time) {
    final day = parseCivilDate(date);
    final minutes = parseTimeMinutes(time);
    if (day == null || minutes == null) return false;
    final wibStart = DateTime.utc(
      day.year,
      day.month,
      day.day,
      minutes ~/ 60,
      minutes % 60,
    ).subtract(wibOffset);
    return !instant.toUtc().isBefore(wibStart);
  }

  /// Days ahead of the activity date a new request must be submitted.
  ///
  /// The app's copy tells students to submit "minimal 1 hari sebelum pemakaian
  /// ruangan", so a request for today is refused and the earliest bookable
  /// civil date is tomorrow in Asia/Jakarta.
  static const int submissionLeadDays = 1;

  /// Earliest WIB civil date a new request may be submitted for at [instant].
  ///
  /// Compared as `YYYY-MM-DD` strings, so the rule never depends on the device
  /// zone: the campus day comes from [wibOffset].
  static String earliestSubmissionDate(DateTime instant) {
    final wib = instant.toUtc().add(wibOffset);
    final today = DateTime.utc(wib.year, wib.month, wib.day);
    return _formatCivil(today.add(const Duration(days: submissionLeadDays)));
  }

  /// Whether [date] is inside the submission cutoff at [instant].
  ///
  /// True for today and any earlier day in Asia/Jakarta. An invalid civil date
  /// is not a cutoff question and returns false.
  static bool isPastSubmissionCutoff(DateTime instant, String date) {
    if (!isValidCivilDate(date)) return false;
    return date.compareTo(earliestSubmissionDate(instant)) < 0;
  }

  static String _formatCivil(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
