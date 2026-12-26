import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../core/resource/reactive_revision.dart';

import '../../../core/helper/date_time_utils.dart';
import '../../schedules/data/models/regular_schedule.dart';
import '../data/models/room.dart';

/// The confirmed catalog and class records a room detail is composed from.
abstract interface class RoomDetailRepository {
  Room? getRoomById(String id);
  List<RegularSchedule> getSchedulesByRoomId(String roomId);
  bool get roomsConfirmed;
  bool get roomsFailed;
  bool get isSyncing;
  VoidCallback listen(VoidCallback listener);
  Future<void> retry();
}

/// What the detail can show for its room right now.
enum RoomDetailState {
  /// First catalog read in flight and the room is not known yet.
  loading,

  /// Confirmed room from the catalog.
  ready,

  /// Unconfirmed cache: the room may have changed until a read succeeds.
  stale,

  /// Read failed and the room is not known yet.
  failed,

  /// Confirmed catalog without this room: it was deleted or never existed.
  missing,
}

/// ViewModel for one room detail route instance.
///
/// The screen never receives an authoritative room snapshot: it passes the
/// route's [roomId] and this model resolves the current room and today's
/// active WIB weekday classes from the confirmed repositories. Each instance
/// is scoped to its own route, so two open details never share state.
class RoomDetailViewModel extends GetxController with ReactiveRevision {
  RoomDetailViewModel({required this.roomId, required this.repository});

  final String roomId;
  final RoomDetailRepository repository;

  /// Current confirmed room, or null while unknown/missing.
  Room? get room => repository.getRoomById(roomId);

  RoomDetailState get state {
    final current = room;
    if (current != null) {
      return repository.roomsConfirmed
          ? RoomDetailState.ready
          : RoomDetailState.stale;
    }
    if (repository.isSyncing) return RoomDetailState.loading;
    if (repository.roomsFailed) return RoomDetailState.failed;
    if (!repository.roomsConfirmed) return RoomDetailState.stale;
    return RoomDetailState.missing;
  }

  /// Active classes for this room on today's WIB weekday, by start time.
  ///
  /// The weekday comes from the injectable campus clock, so a device in
  /// another zone agrees across midnight.
  List<RegularSchedule> get todayClasses {
    final weekday = CampusTime.todayWeekday();
    final list =
        repository
            .getSchedulesByRoomId(roomId)
            .where((s) => s.isActive && s.dayOfWeek == weekday)
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
    return list;
  }

  /// Booking is only offered for a confirmed, active room.
  bool get canBook =>
      state == RoomDetailState.ready && (room?.isActive ?? false);

  /// Rechecks the catalog; keeps the current route while the read runs.
  Future<void> reload() => repository.retry();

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
