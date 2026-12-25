/// Occupancy projection for one room on one WIB civil date.
///
/// Carries only what the calendar needs: the authoritative room status, the
/// closures covering the date, the active weekday classes and the approved
/// bookings as two time keys. No requester, purpose or evidence is present.
class RoomAvailability {
  const RoomAvailability({
    required this.roomId,
    required this.roomActive,
    required this.date,
    required this.dayOfWeek,
    required this.isBlockedByBlackout,
    required this.regularIntervals,
    required this.approvedIntervals,
  });

  /// Server room ID this projection belongs to.
  final String roomId;

  /// Authoritative `room.isActive` from the same snapshot.
  final bool roomActive;

  /// Civil date (`YYYY-MM-DD`) the projection was computed for.
  final String date;

  /// Monday 1 through Sunday 7.
  final int dayOfWeek;

  /// True when an active closure covers [date] for this room (or campus-wide).
  final bool isBlockedByBlackout;

  /// Active weekday class intervals as `(startTime, endTime)` pairs.
  final List<({String startTime, String endTime})> regularIntervals;

  /// Approved booking intervals; never any other status.
  final List<({String startTime, String endTime})> approvedIntervals;

  /// True when this room can accept a new booking at all on [date].
  bool get isBookable =>
      roomActive && !isBlockedByBlackout && dayOfWeek >= 1 && dayOfWeek <= 7;

  /// Every interval that occupies time, classes first then approved bookings.
  List<({String startTime, String endTime})> get occupiedIntervals => [
    ...regularIntervals,
    ...approvedIntervals,
  ];
}
