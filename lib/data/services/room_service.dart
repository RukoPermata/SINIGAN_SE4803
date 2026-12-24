import '../../models/room.dart';
import 'transport.dart';

typedef RefreshRunner = Future<R> Function<R>(Future<R> Function() call);

/// Endpoint service for room CRUD over the shared [ApiTransport].
///
/// Every request runs through the injected refresh runner so room calls share
/// the client's single rotation path. Responses are validated before returning:
/// rooms must be complete with a server ID, and deletes must be confirmed.
class RoomService {
  RoomService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  Future<List<Room>> getRooms() {
    return withRefresh(
      () => transport.request<List<Room>>(
        'get',
        '/rooms',
        parse: (b) {
          if (b is! List) throw const FormatException('Expected room list');
          return b.map(_parseRoom).toList();
        },
      ),
    );
  }

  Future<Room> createRoom(Room room) {
    return withRefresh(
      () => transport.request<Room>(
        'post',
        '/rooms',
        body: _payload(room),
        parse: (b) => _parseRoom(b),
      ),
    );
  }

  Future<Room> updateRoom(Room room) {
    return withRefresh(
      () => transport.request<Room>(
        'patch',
        '/rooms/${room.id}',
        body: _payload(room),
        parse: (b) {
          final saved = _parseRoom(b);
          if (saved.id != room.id) {
            throw const FormatException('Room ID does not match request');
          }
          return saved;
        },
      ),
    );
  }

  Future<Room> toggleRoomStatus(String id) {
    return withRefresh(
      () => transport.request<Room>(
        'patch',
        '/rooms/$id/toggle-status',
        body: {},
        parse: (b) {
          final saved = _parseRoom(b);
          if (saved.id != id) {
            throw const FormatException('Room ID does not match request');
          }
          return saved;
        },
      ),
    );
  }

  Future<void> deleteRoom(String id) {
    return withRefresh(
      () => transport.request<void>(
        'delete',
        '/rooms/$id',
        parse: (b) {
          if (b is! Map ||
              b['deleted'] != true ||
              b['id'] is! String ||
              (b['id'] as String) != id) {
            throw const FormatException('Deletion was not confirmed');
          }
        },
      ),
    );
  }

  static Map<String, dynamic> _payload(Room room) => {
    'name': room.name,
    'building': room.building,
    'floor': room.floor,
    'capacity': room.capacity,
    'facilities': room.facilities,
    'imageUrl': room.imageUrl,
    'isActive': room.isActive,
    'targetLayout': room.targetLayout,
    'description': room.description,
    'locationNotes': room.locationNotes,
    if (room.latitude != null) 'latitude': room.latitude,
    if (room.longitude != null) 'longitude': room.longitude,
  };

  static Room _parseRoom(dynamic body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('Expected room object');
    }
    final id = body['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Room has no server ID');
    }
    for (final key in const [
      'name',
      'building',
      'imageUrl',
      'targetLayout',
      'description',
      'locationNotes',
    ]) {
      if (body[key] is! String) {
        throw FormatException('Room field $key is missing');
      }
    }
    if ((body['name'] as String).trim().isEmpty ||
        (body['building'] as String).trim().isEmpty) {
      throw const FormatException('Room name and building are required');
    }
    if (body['floor'] is! num ||
        body['capacity'] is! num ||
        body['isActive'] is! bool) {
      throw const FormatException('Room has invalid fields');
    }
    final facilities = body['facilities'];
    if (facilities is! List || facilities.any((e) => e is! String)) {
      throw const FormatException('Room facilities are invalid');
    }
    for (final key in const ['latitude', 'longitude']) {
      final value = body[key];
      if (value != null && value is! num) {
        throw FormatException('Room field $key is invalid');
      }
    }
    return Room.fromJson(body);
  }
}
