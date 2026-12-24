import '../../shared/data/repositories/room_repository.dart';

/// Registers the shared room repository in the GetX container so every screen
/// and the store resolve the same cache instance.
class RoomBinding {
  const RoomBinding._();

  static RoomRepository register() => RoomRepository.instance;
}
