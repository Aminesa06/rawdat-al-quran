import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/attendance/data/supabase_attendance_repository.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_record.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart' as app_auth;
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeBatch extends Fake implements Batch {
  _FakeBatch(this._db);
  final _FakeDatabase _db;
  final List<void Function()> _ops = [];

  @override
  void delete(String table, {String? where, List<Object?>? whereArgs}) {
    _ops.add(() => _db.deleteCalls
        .add((table: table, where: where, whereArgs: whereArgs)));
  }

  @override
  void insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    _ops.add(
        () => _db.insertedRows.add((table: table, values: Map.of(values))));
  }

  @override
  Future<List<Object?>> commit({
    bool? exclusive,
    bool? noResult,
    bool? continueOnError,
  }) async {
    for (final op in _ops) {
      op();
    }
    return const [];
  }
}

class _FakeTransaction extends Fake implements Transaction {
  _FakeTransaction(this._db);
  final _FakeDatabase _db;

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    _db.insertedRows.add((table: table, values: Map.of(values)));
    return 1;
  }

  @override
  Future<int> delete(String table,
      {String? where, List<Object?>? whereArgs}) async {
    _db.deleteCalls.add((table: table, where: where, whereArgs: whereArgs));
    return 1;
  }
}

class _FakeDatabase extends Fake implements Database {
  final List<({String table, Map<String, Object?> values})> insertedRows = [];
  final List<({String table, String? where, List<Object?>? whereArgs})>
      deleteCalls = [];
  List<Map<String, Object?>> queryResult = [];
  int transactionCount = 0;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) async {
    transactionCount++;
    return action(_FakeTransaction(this));
  }

  @override
  Batch batch() => _FakeBatch(this);

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    return queryResult;
  }
}

class _FakeLocalDatabase extends Fake implements LocalDatabase {
  _FakeLocalDatabase(this._db);
  final _FakeDatabase _db;

  @override
  Future<Database> get database async => _db;
}

class _ThrowingSupabaseClient extends Fake implements SupabaseClient {
  _ThrowingSupabaseClient(this._error, User user)
      : _auth = _FakeGoTrueClient(user);

  final Object _error;
  final GoTrueClient _auth;

  @override
  GoTrueClient get auth => _auth;

  @override
  SupabaseQueryBuilder from(String table) => throw _error;
}

class _FakeGoTrueClient extends Fake implements GoTrueClient {
  _FakeGoTrueClient(this._user);

  final User _user;

  @override
  User? get currentUser => _user;
}

User _supabaseUser(String id) => User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-12-18T00:00:00.000Z',
    );

UserProfile _actor() => UserProfile(
      id: 'u-1',
      username: 'instructor_1',
      fullName: 'مؤطر 1',
      role: UserRole.instructor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

AttendanceRecord _record() => AttendanceRecord(
      id: 'att-1',
      sessionId: 'sess-1',
      studentId: 'stu-1',
      status: AttendanceStatus.present,
      source: AttendanceSource.manual,
      recordedBy: 'u-1',
      recordedAtDevice: DateTime.utc(2026, 12, 18, 8, 5),
    );

DirectWriteGuard _offlineGuard() => DirectWriteGuard(
      authState: app_auth.AuthState.authenticated(_actor()),
      supabase: null,
      syncIdentity: const SyncIdentity('u-1'),
    );

void main() {
  group('Step 4.2.3 SupabaseAttendanceRepository', () {
    test(
        'saveAttendance persists locally and enqueues insert in sync_queue inside transaction',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseAttendanceRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        directWriteGuard: _offlineGuard(),
      );

      final saved =
          await repo.saveAttendance(actor: _actor(), record: _record());

      expect(db.transactionCount, 1);
      expect(saved.syncStatus, 'pending');
      expect(saved.isFromCache, isTrue);
      expect(
          db.insertedRows.any((r) =>
              r.table == 'local_attendance' &&
              r.values['sync_status'] == 'pending'),
          isTrue);
      expect(
        db.insertedRows.any((r) =>
            r.table == 'sync_queue' &&
            r.values['operation_type'] == 'insert' &&
            r.values['status'] == 'pending'),
        isTrue,
      );
    });

    test('updateAttendance persists locally and enqueues update in sync_queue',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseAttendanceRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        directWriteGuard: _offlineGuard(),
      );

      final updated =
          await repo.updateAttendance(actor: _actor(), record: _record());

      expect(db.transactionCount, 1);
      expect(updated.syncStatus, 'pending');
      expect(
        db.insertedRows.any((r) =>
            r.table == 'sync_queue' &&
            r.values['operation_type'] == 'update' &&
            r.values['status'] == 'pending'),
        isTrue,
      );
    });

    test('fetchAttendanceForSession preserves pending records when caching',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseAttendanceRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );
      db.queryResult = [_record().toSqliteMap()];

      final rows = await repo.fetchAttendanceForSession(
          user: _actor(), sessionId: 'sess-1');
      expect(rows, hasLength(1));
      expect(rows.first.isFromCache, isTrue);
    });

    test(
        'fetchAttendanceForSession falls back to local_attendance on network error',
        () async {
      final db = _FakeDatabase()..queryResult = [_record().toSqliteMap()];
      final repo = SupabaseAttendanceRepository(
        supabase: _ThrowingSupabaseClient(
          Exception('socket timeout'),
          _supabaseUser('u-1'),
        ),
        localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      final rows = await repo.fetchAttendanceForSession(
          user: _actor(), sessionId: 'sess-1');

      expect(rows, hasLength(1));
      expect(rows.first.id, 'att-1');
      expect(rows.first.isFromCache, isTrue);
    });

    test(
        'saveAttendance and fetchAttendanceForSession do not treat PostgrestException as offline',
        () async {
      final db = _FakeDatabase();
      const identity = SyncIdentity('u-1', canSyncRemotely: true);
      final client = _ThrowingSupabaseClient(
        const PostgrestException(message: 'permission denied', code: '42501'),
        _supabaseUser('u-1'),
      );
      final repo = SupabaseAttendanceRepository(
        supabase: client,
        syncIdentity: identity,
        directWriteGuard: DirectWriteGuard(
          authState: app_auth.AuthState.authenticated(_actor()),
          supabase: client,
          syncIdentity: identity,
        ),
        localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      await expectLater(
        repo.fetchAttendanceForSession(user: _actor(), sessionId: 'sess-1'),
        throwsA(isA<PostgrestException>()),
      );

      await expectLater(
        repo.saveAttendance(actor: _actor(), record: _record()),
        throwsA(isA<UnauthorizedAttendanceActionException>()),
      );
    });
  });
}
