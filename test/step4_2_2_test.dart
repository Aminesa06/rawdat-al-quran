import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_record.dart';

void main() {
  group('Step 4.2.2 Attendance Domain Models', () {
    test('AttendanceStatus and AttendanceSource map db values accurately', () {
      expect(
          AttendanceStatus.values.map((e) => e.dbValue), ['present', 'absent']);
      expect(AttendanceSource.values.map((e) => e.dbValue), ['manual', 'qr']);
      expect(AttendanceStatus.fromDb('present'), AttendanceStatus.present);
      expect(AttendanceStatus.fromDb('absent'), AttendanceStatus.absent);
      expect(AttendanceSource.fromDb('qr'), AttendanceSource.qr);
      expect(AttendanceSource.fromDb('manual'), AttendanceSource.manual);
    });

    test('AttendanceRecord converts to/from Supabase JSON and SQLite map', () {
      final json = {
        'id': 'att-1',
        'session_id': 'sess-1',
        'student_id': 'stu-1',
        'status': 'absent',
        'source': 'manual',
        'absence_note': 'عذر عائلي',
        'recorded_by': 'u-1',
        'recorded_at_device': '2026-12-18T08:15:00.000Z',
        'synced_at_server': '2026-12-18T08:15:05.000Z',
        'is_late_entry': true,
        'updated_by': 'u-2',
        'updated_at': '2026-12-18T09:00:00.000Z',
      };

      final record = AttendanceRecord.fromJson(json);
      expect(record.id, 'att-1');
      expect(record.status, AttendanceStatus.absent);
      expect(record.source, AttendanceSource.manual);
      expect(record.absenceNote, 'عذر عائلي');
      expect(record.isLateEntry, isTrue);
      expect(record.isFromCache, isFalse);

      final outJson = record.toJson();
      expect(outJson.containsKey('isFromCache'), isFalse);
      expect(outJson['status'], 'absent');
      expect(outJson['is_late_entry'], isTrue);

      final sqliteMap = record.toSqliteMap();
      expect(sqliteMap['sync_status'], 'synced');
      final fromSqlite = AttendanceRecord.fromSqliteMap(sqliteMap);
      expect(fromSqlite.id, record.id);
      expect(fromSqlite.absenceNote, 'عذر عائلي');
      expect(fromSqlite.isFromCache, isTrue);
    });
  });
}
