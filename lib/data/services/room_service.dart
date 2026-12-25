import '../../config/network/api_client.dart';
import '../../config/network/api_transport.dart';
import '../../feature/rooms/data/models/room.dart';

/// Endpoint service for room CRUD over the shared [ApiTransport].
///
/// Every request runs through the injected refresh runner so room calls share
/// the client's single rotation path. Responses are validated before returning:
/// rooms must be complete with a server ID, and deletes must be confirmed.
abstract class RoomApi {
  Future<List<Room>> getRooms();
  Future<Room> createRoom(Room room);
  Future<Room> updateRoom(Room room);
  Future<Room> toggleRoomStatus(String id);
  Future<void> deleteRoom(String id);
}

class RoomService implements RoomApi {
  RoomService({required this.transport, required this.withRefresh});

  final ApiTransport transport;
  final RefreshRunner withRefresh;

  @override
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

  @override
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

  @override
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

  @override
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

  @override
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

/// Production adapter: delegates to [RoomService] built from the shared client
/// at call time so a swapped connect is picked up.
class ApiClientRoomApi implements RoomApi, RemoteApi {
  const ApiClientRoomApi();

  RoomService get _service => RoomService(
    transport: ApiClient.instance.transport,
    withRefresh: ApiClient.instance.withRefresh,
  );

  @override
  @override
  Future<List<Room>> getRooms() => _service.getRooms();
  @override
  @override
  Future<Room> createRoom(Room room) => _service.createRoom(room);
  @override
  @override
  Future<Room> updateRoom(Room room) => _service.updateRoom(room);
  @override
  @override
  Future<Room> toggleRoomStatus(String id) => _service.toggleRoomStatus(id);
  @override
  @override
  Future<void> deleteRoom(String id) => _service.deleteRoom(id);
}
