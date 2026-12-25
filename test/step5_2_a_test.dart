import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';

void main() {
  group('Step 5.2-A MemorizationRecord', () {
    test('creates model with default optional fields', () {
      final record = MemorizationRecord(
        id: 'mem-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        surahNumber: 114,
        ayahFrom: 1,
        ayahTo: 6,
        pageNumber: 604,
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
      );

      expect(record.isLateEntry, isFalse);
      expect(record.syncStatus, 'synced');
      expect(record.isFromCache, isFalse);
      expect(record.syncedAtServer, isNull);
      expect(record.createdAt, isNull);
    });

    test(
        'converts to/from Supabase JSON and preserves registration & sync fields',
        () {
      final json = {
        'id': 'mem-1',
        'session_id': 'sess-1',
        'student_id': 'stu-1',
        'surah_number': 112,
        'ayah_from': 1,
        'ayah_to': 4,
        'page_number': 604,
        'recorded_by': 'u-1',
        'recorded_at_device': '2026-12-18T09:00:00.000Z',
        'synced_at_server': '2026-12-18T09:00:05.000Z',
        'is_late_entry': true,
        'created_at': '2026-12-18T09:00:05.000Z',
      };

      final record = MemorizationRecord.fromJson(json);
      expect(record.surahNumber, 112);
      expect(record.ayahFrom, 1);
      expect(record.ayahTo, 4);
      expect(record.pageNumber, 604);
      expect(record.isLateEntry, isTrue);
      expect(record.syncedAtServer, DateTime.utc(2026, 12, 18, 9, 0, 5));
      expect(record.createdAt, DateTime.utc(2026, 12, 18, 9, 0, 5));
      expect(record.syncStatus, 'synced');
      expect(record.isFromCache, isFalse);

      final outJson = record.toJson();
      expect(outJson['surah_number'], 112);
      expect(outJson['is_late_entry'], isTrue);
      expect(outJson.containsKey('isFromCache'), isFalse);
    });

    test('converts to/from SQLite map and preserves sync_status', () {
      final record = MemorizationRecord(
        id: 'mem-2',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        surahNumber: 113,
        ayahFrom: 1,
        ayahTo: 5,
        pageNumber: 604,
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 10),
        syncStatus: 'pending',
      );

      final map = record.toSqliteMap();
      expect(map['sync_status'], 'pending');
      expect(map['surah_number'], 113);

      final fromMap = MemorizationRecord.fromSqliteMap(map);
      expect(fromMap.id, 'mem-2');
      expect(fromMap.syncStatus, 'pending');
      expect(fromMap.isFromCache, isTrue);
    });
  });
}
