import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sini_gan/data/mock_data_store.dart';
import 'package:sini_gan/models/booking.dart';
import 'package:sini_gan/models/regular_schedule.dart';
import 'package:sini_gan/models/room.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await MockDataStore.instance.clear();
  });

  test('load() restores collections from stored JSON', () async {
    SharedPreferences.setMockInitialValues({
      'sg_rooms': jsonEncode([
        {
          'id': 'room-test',
          'name': 'Ruang Uji',
          'building': 'Gedung Uji',
          'floor': 4,
          'capacity': 25,
          'facilities': ['AC'],
          'imageUrl': '',
          'isActive': true,
          'targetLayout': 'Standard',
          'description': '',
          'locationNotes': '',
        }
      ]),
      'sg_bookings': jsonEncode([]),
      'sg_schedules': jsonEncode([]),
      'sg_blackouts': jsonEncode([]),
    });

    await MockDataStore.instance.load();

    expect(MockDataStore.instance.rooms.length, 1);
    expect(MockDataStore.instance.rooms.single.name, 'Ruang Uji');
    expect(MockDataStore.instance.rooms.single.floor, 4);
  });

  test('bookingsForUser filters bookings by NIM', () {
    MockDataStore.instance.addBooking(
      Booking(
        id: 'book-1',
        roomId: 'room-1',
        roomName: 'TULT-0701',
        building: 'TULT',
        userName: 'Raka',
        userNim: '103022400032',
        date: DateTime(2026, 12, 20),
        startTime: '09:00',
        endTime: '11:00',
        purpose: 'Study',
      ),
    );

    final raka = MockDataStore.instance.bookingsForUser('103022400032');
    expect(raka.length, 1);
    expect(raka.every((b) => b.userNim == '103022400032'), isTrue);
  });

  test('isSlotAvailable blocks class hours but allows free weekend slots', () {
    MockDataStore.instance.addRoom(
      const Room(
        id: 'room-tult-0701',
        name: 'TULT-0701',
        building: 'TULT',
        floor: 7,
        capacity: 40,
        facilities: ['AC'],
        imageUrl: '',
      ),
    );
    MockDataStore.instance.addRegularSchedule(
      const RegularSchedule(
        id: 'sched-1',
        roomId: 'room-tult-0701',
        roomName: 'TULT-0701',
        courseCode: 'SE4803',
        courseName: 'Mobile Dev',
        lecturerName: 'Dr. Budi',
        classGroup: 'SE-48-03',
        dayOfWeek: 1,
        startTime: '07:30',
        endTime: '10:30',
        semester: 'Even',
      ),
    );

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.add(Duration(days: (8 - now.weekday) % 7));
    final sunday = monday.add(const Duration(days: 6));

    expect(
      MockDataStore.instance
          .isSlotAvailable('room-tult-0701', monday, 8 * 60, 9 * 60),
      isFalse,
    );
    expect(
      MockDataStore.instance
          .isSlotAvailable('room-tult-0701', sunday, 8 * 60, 9 * 60),
      isTrue,
    );
    expect(
      MockDataStore.instance
          .isSlotAvailable('room-tult-0701', sunday, 9 * 60, 9 * 60),
      isFalse,
    );
  });
}
