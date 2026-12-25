import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart' as app_auth;
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/memorization/data/supabase_memorization_repository.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';
import 'package:rawdat_al_quran/features/ratings/domain/student_rating.dart';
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

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    _db.updateCount++;
    return 1;
  }
}

class _FakeDatabase extends Fake implements Database {
  final List<({String table, Map<String, Object?> values})> insertedRows = [];
  final List<({String table, String? where, List<Object?>? whereArgs})>
      deleteCalls = [];
  List<Map<String, Object?>> queryResult = [];
  int transactionCount = 0;
  int updateCount = 0;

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
  _ThrowingSupabaseClient(this._error, {User? currentUser})
      : _auth = _FakeGoTrueClient(currentUser);

  final Object _error;
  final GoTrueClient _auth;

  @override
  GoTrueClient get auth => _auth;

  @override
  SupabaseQueryBuilder from(String table) => throw _error;
}

class _FakeGoTrueClient extends Fake implements GoTrueClient {
  _FakeGoTrueClient(this._user);

  final User? _user;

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

DirectWriteGuard _offlineGuard() => DirectWriteGuard(
      authState: app_auth.AuthState.authenticated(_actor()),
      supabase: null,
      syncIdentity: const SyncIdentity('u-1'),
    );

MemorizationRecord _record({
  String id = 'mem-1',
  int surahNumber = 114,
  int ayahFrom = 1,
  int ayahTo = 6,
  int pageNumber = 604,
}) =>
    MemorizationRecord(
      id: id,
      sessionId: 'sess-1',
      studentId: 'stu-1',
      surahNumber: surahNumber,
      ayahFrom: ayahFrom,
      ayahTo: ayahTo,
      pageNumber: pageNumber,
      recordedBy: 'u-1',
      recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
    );

StudentRating _rating({
  String id = 'rating-1',
  int stars = 5,
}) => StudentRating(
      id: id,
      sessionId: 'sess-1',
      studentId: 'stu-1',
      stars: stars,
      comment: 'جيد',
      ratedBy: 'u-1',
      recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 1),
    );

void main() {
  final quranService = QuranWarshService(
    assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
  );

  group('Step 5.2-C SupabaseMemorizationRepository', () {
    test(
        'saveMemorizationWithRating persists both records and queue operations atomically',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseMemorizationRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        directWriteGuard: _offlineGuard(),
      );

      final saved = await repo.saveMemorizationWithRating(
        actor: _actor(),
        memorization: _record(),
        rating: _rating(),
      );

      expect(db.transactionCount, 1);
      expect(saved.memorization.syncStatus, 'pending');
      expect(saved.memorization.isFromCache, isTrue);
      expect(saved.rating.syncStatus, 'pending');
      expect(saved.rating.isFromCache, isTrue);
      expect(
        db.insertedRows.any((r) =>
            r.table == 'local_memorization' &&
            r.values['sync_status'] == 'pending'),
        isTrue,
      );
      expect(
        db.insertedRows.any((r) =>
            r.table == 'local_ratings' && r.values['sync_status'] == 'pending'),
        isTrue,
      );
      expect(
        db.insertedRows
            .where((r) => r.table == 'sync_queue')
            .map((r) => r.values['entity_type'])
            .toSet(),
        containsAll(<Object?>['memorization', 'rating']),
      );
    });

    test(
        'allows multiple memorization records for the same student in the same session',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseMemorizationRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        directWriteGuard: _offlineGuard(),
      );

      final first = await repo.saveMemorizationWithRating(
        actor: _actor(),
        memorization: _record(id: 'mem-1'),
        rating: _rating(id: 'rating-1'),
      );
      final second = await repo.saveMemorizationWithRating(
        actor: _actor(),
        memorization:
            _record(id: 'mem-2', surahNumber: 113, ayahFrom: 1, ayahTo: 5),
        rating: _rating(id: 'rating-2', stars: 4),
      );

      expect(first.memorization.id, 'mem-1');
      expect(second.memorization.id, 'mem-2');
      expect(db.transactionCount, 2);
      expect(db.insertedRows.where((r) => r.table == 'local_memorization'),
          hasLength(2));
      expect(db.insertedRows.where((r) => r.table == 'local_ratings'),
          hasLength(2));
    });

    test(
        'updateMemorizationWithRating updates both records and queue operations atomically',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseMemorizationRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        directWriteGuard: _offlineGuard(),
      );

      final updated = await repo.updateMemorizationWithRating(
        actor: _actor(),
        memorization: _record(),
        rating: _rating(),
      );

      expect(db.transactionCount, 1);
      expect(updated.memorization.syncStatus, 'pending');
      expect(updated.rating.syncStatus, 'pending');
      expect(db.updateCount, 2);
      expect(
        db.insertedRows
            .where((r) => r.table == 'sync_queue')
            .map((r) => r.values['entity_type'])
            .toSet(),
        containsAll(<Object?>['memorization', 'rating']),
      );
    });

    test(
        'fetches memorization for session and student from local cache on network error',
        () async {
      final db = _FakeDatabase()..queryResult = [_record().toSqliteMap()];
      final repo = SupabaseMemorizationRepository(
        supabase: _ThrowingSupabaseClient(Exception('socket timeout')),
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
      );

      final bySession = await repo.fetchMemorizationForSession(
          user: _actor(), sessionId: 'sess-1');
      final byStudent = await repo.fetchMemorizationForStudent(
          user: _actor(), studentId: 'stu-1');

      expect(bySession, hasLength(1));
      expect(bySession.first.isFromCache, isTrue);
      expect(byStudent, hasLength(1));
      expect(byStudent.first.isFromCache, isTrue);
    });

    test('does not treat PostgrestException as offline error', () async {
      final db = _FakeDatabase();
      const identity = SyncIdentity('u-1', canSyncRemotely: true);
      final client = _ThrowingSupabaseClient(
        const PostgrestException(message: 'permission denied', code: '42501'),
        currentUser: _supabaseUser('u-1'),
      );
      final repo = SupabaseMemorizationRepository(
        supabase: client,
        syncIdentity: identity,
        directWriteGuard: DirectWriteGuard(
          authState: app_auth.AuthState.authenticated(_actor()),
          supabase: client,
          syncIdentity: identity,
        ),
        rpcCaller: (_, __) async => throw const PostgrestException(
              message: 'permission denied',
              code: '42501',
            ),
        localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
      );

      await expectLater(
        repo.fetchMemorizationForSession(user: _actor(), sessionId: 'sess-1'),
        throwsA(isA<PostgrestException>()),
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _record(),
          rating: _rating(),
        ),
        throwsA(isA<UnauthorizedMemorizationActionException>()),
      );
    });

    test(
        'validates surah, ayah range, and page number against QuranWarshService',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseMemorizationRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        directWriteGuard: _offlineGuard(),
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _record(ayahFrom: 5, ayahTo: 2),
          rating: _rating(),
        ),
        throwsA(isA<InvalidMemorizationDataException>()),
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _record(surahNumber: 115),
          rating: _rating(),
        ),
        throwsA(isA<InvalidMemorizationDataException>()),
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _record(surahNumber: 114, ayahTo: 99),
          rating: _rating(),
        ),
        throwsA(isA<InvalidMemorizationDataException>()),
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _record(pageNumber: 605),
          rating: _rating(),
        ),
        throwsA(isA<InvalidMemorizationDataException>()),
      );
    });
  });
}
