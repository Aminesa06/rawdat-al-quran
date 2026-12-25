import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/features/attendance/data/supabase_attendance_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeDatabase extends Fake implements Database {
  List<Map<String, Object?>> rawQueryResult = [];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    return rawQueryResult;
  }
}

class _FakeLocalDatabase extends Fake implements LocalDatabase {
  _FakeLocalDatabase(this._db);
  final _FakeDatabase _db;

  @override
  Future<Database> get database async => _db;
}

class _ThrowingSupabaseClient extends Fake implements SupabaseClient {
  _ThrowingSupabaseClient(this._error);
  final Object _error;

  @override
  SupabaseQueryBuilder from(String table) => throw _error;
}

UserProfile _actor() => UserProfile(
      id: 'u-1',
      username: 'instructor_1',
      fullName: 'مؤطر 1',
      role: UserRole.instructor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  group('Step 4.2.6-A Consecutive Absences Calculation', () {
    test(
        'counts 3 consecutive absences, resets on present, ignores unrecorded & disallowed & current session',
        () {
      final rows = <Map<String, dynamic>>[
        // Current session (must be ignored)
        {
          'student_id': 'stu-1',
          'status': 'absent',
          'session_id': 'sess-current',
          'session_date': '2026-12-18',
          'start_time': '10:00:00',
          'allowed_ops': {'attendance': true},
        },
        // stu-1: 3 consecutive absences
        {
          'student_id': 'stu-1',
          'status': 'absent',
          'session_id': 'sess-3',
          'session_date': '2026-12-17',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        {
          'student_id': 'stu-1',
          'status': 'absent',
          'session_id': 'sess-2',
          'session_date': '2026-12-16',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        {
          'student_id': 'stu-1',
          'status': 'absent',
          'session_id': 'sess-1',
          'session_date': '2026-12-15',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        // stu-2: 2 absences then present (most recent is present -> 0)
        {
          'student_id': 'stu-2',
          'status': 'present',
          'session_id': 'sess-3',
          'session_date': '2026-12-17',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        {
          'student_id': 'stu-2',
          'status': 'absent',
          'session_id': 'sess-2',
          'session_date': '2026-12-16',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        {
          'student_id': 'stu-2',
          'status': 'absent',
          'session_id': 'sess-1',
          'session_date': '2026-12-15',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        // stu-3: 1 absence, sess-2 has no record for stu-3 (not counted as absence), sess-1 is present
        {
          'student_id': 'stu-3',
          'status': 'absent',
          'session_id': 'sess-3',
          'session_date': '2026-12-17',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        {
          'student_id': 'stu-3',
          'status': 'present',
          'session_id': 'sess-1',
          'session_date': '2026-12-15',
          'start_time': '08:00:00',
          'allowed_ops': {'attendance': true},
        },
        // Disallowed attendance session (must be ignored)
        {
          'student_id': 'stu-3',
          'status': 'absent',
          'session_id': 'sess-activity',
          'session_date': '2026-12-17',
          'start_time': '14:00:00',
          'allowed_ops': {'attendance': false},
        },
      ];

      final result =
          SupabaseAttendanceRepository.countConsecutiveAbsencesFromRows(
        rows: rows,
        currentSessionId: 'sess-current',
        beforeDateStr: '2026-12-18',
        beforeStartTime: '10:00:00',
      );

      expect(result['stu-1'], 3);
      expect(result['stu-2'], 0);
      expect(result['stu-3'], 1);
    });

    test('falls back to SQLite local_attendance + local_sessions when offline',
        () async {
      final db = _FakeDatabase()
        ..rawQueryResult = [
          {
            'student_id': 'stu-1',
            'status': 'absent',
            'session_id': 'sess-3',
            'session_date': '2026-12-17',
            'start_time': '08:00:00',
            'allowed_ops': '{"attendance":true}',
          },
          {
            'student_id': 'stu-1',
            'status': 'absent',
            'session_id': 'sess-2',
            'session_date': '2026-12-16',
            'start_time': '08:00:00',
            'allowed_ops': '{"attendance":true}',
          },
          {
            'student_id': 'stu-1',
            'status': 'absent',
            'session_id': 'sess-1',
            'session_date': '2026-12-15',
            'start_time': '08:00:00',
            'allowed_ops': '{"attendance":true}',
          },
        ];

      final repo = SupabaseAttendanceRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      final result = await repo.fetchConsecutiveAbsencesForGroup(
        user: _actor(),
        groupId: 'g-1',
        currentSessionId: 'sess-current',
        beforeSessionDate: DateTime(2026, 12, 18),
        beforeStartTime: '10:00:00',
      );

      expect(result['stu-1'], 3);
    });

    test('rethrows PostgrestException instead of falling back to SQLite',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseAttendanceRepository(
        supabase: _ThrowingSupabaseClient(
          const PostgrestException(message: 'permission denied', code: '42501'),
        ),
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      await expectLater(
        repo.fetchConsecutiveAbsencesForGroup(
          user: _actor(),
          groupId: 'g-1',
          currentSessionId: 'sess-current',
          beforeSessionDate: DateTime(2026, 12, 18),
          beforeStartTime: '10:00:00',
        ),
        throwsA(isA<PostgrestException>()),
      );
    });
  });
}
