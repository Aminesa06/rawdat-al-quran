import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
import 'package:rawdat_al_quran/features/schedules/domain/weekly_schedule.dart';

void main() {
  group('Step 4.1.3 Schedule Domain Models', () {
    test('WeeklySchedule converts to/from Supabase JSON and SQLite map', () {
      final json = {
        'id': 'ws-1',
        'group_id': 'g-1',
        'week_start_date': '2026-12-20',
        'copied_from_week_id': 'ws-0',
        'created_by': 'u-1',
        'created_at': '2026-12-18T10:00:00.000Z',
      };

      final schedule = WeeklySchedule.fromJson(json);
      expect(schedule.id, 'ws-1');
      expect(schedule.groupId, 'g-1');
      expect(schedule.weekStartDate, DateTime(2026, 12, 20));
      expect(schedule.copiedFromWeekId, 'ws-0');
      expect(schedule.createdBy, 'u-1');
      expect(schedule.isFromCache, isFalse);

      expect(schedule.toJson()['week_start_date'], '2026-12-20');

      final sqliteMap = schedule.toSqliteMap();
      final fromSqlite = WeeklySchedule.fromSqliteMap(sqliteMap);
      expect(fromSqlite.id, schedule.id);
      expect(fromSqlite.groupId, schedule.groupId);
      expect(fromSqlite.copiedFromWeekId, schedule.copiedFromWeekId);
      expect(fromSqlite.isFromCache, isTrue);
    });

    test('GroupSession converts to/from Supabase JSON and SQLite map', () {
      final json = {
        'id': 'sess-1',
        'weekly_schedule_id': 'ws-1',
        'group_id': 'g-1',
        'session_type': 'memorization',
        'allowed_ops': {
          'attendance': true,
          'memorization': true,
          'rating': false,
        },
        'session_date': '2026-12-21',
        'start_time': '08:00:00',
        'end_time': '10:00:00',
        'is_exceptional': true,
        'created_by': 'u-1',
        'created_at': '2026-12-18T10:00:00.000Z',
        'updated_at': '2026-12-18T11:00:00.000Z',
      };

      final session = GroupSession.fromJson(json);
      expect(session.id, 'sess-1');
      expect(session.weeklyScheduleId, 'ws-1');
      expect(session.sessionType, SessionType.memorization);
      expect(session.allowedOps.attendance, isTrue);
      expect(session.allowedOps.memorization, isTrue);
      expect(session.allowedOps.rating, isFalse);
      expect(session.isExceptional, isTrue);
      expect(session.isFromCache, isFalse);

      final sqliteMap = session.toSqliteMap();
      expect(sqliteMap['is_exceptional'], 1);
      final fromSqlite = GroupSession.fromSqliteMap(sqliteMap);
      expect(fromSqlite.id, session.id);
      expect(fromSqlite.weeklyScheduleId, 'ws-1');
      expect(fromSqlite.allowedOps.rating, isFalse);
      expect(fromSqlite.isExceptional, isTrue);
      expect(fromSqlite.isFromCache, isTrue);
    });

    test('Other sessions never expose individual operations', () {
      final session = GroupSession.fromJson({
        'id': 'other-1',
        'group_id': 'g-1',
        'session_type': 'other',
        'allowed_ops': {'attendance': true, 'memorization': true, 'rating': true},
        'session_date': '2026-12-21',
        'start_time': '08:00:00',
        'end_time': '10:00:00',
        'is_exceptional': false,
        'updated_at': '2026-12-18T11:00:00.000Z',
      });

      expect(session.allowedOps.attendance, isFalse);
      expect(session.allowedOps.memorization, isFalse);
      expect(session.allowedOps.rating, isFalse);
    });
  });
}
