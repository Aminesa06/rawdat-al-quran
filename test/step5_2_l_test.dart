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
import 'package:rawdat_al_quran/features/ratings/data/supabase_ratings_repository.dart';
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

StudentRating _rating({int stars = 5}) => StudentRating(
      id: 'rat-1',
      sessionId: 'sess-1',
      studentId: 'stu-1',
      stars: stars,
      comment: 'ممتاز',
      ratedBy: 'u-1',
      recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
    );

MemorizationRecord _memorization() => MemorizationRecord(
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

void main() {
  group('Step 5.2-L StudentRating & SupabaseRatingsRepository', () {
    test('StudentRating converts to/from JSON and SQLite map', () {
      final json = {
        'id': 'rat-1',
        'session_id': 'sess-1',
        'student_id': 'stu-1',
        'stars': 4,
        'comment': 'جيد جداً',
        'rated_by': 'u-1',
        'recorded_at_device': '2026-12-18T09:00:00.000Z',
        'is_late_entry': true,
      };

      final rating = StudentRating.fromJson(json);
      expect(rating.stars, 4);
      expect(rating.comment, 'جيد جداً');
      expect(rating.isLateEntry, isTrue);
      expect(rating.isFromCache, isFalse);

      final sqliteMap = rating.toSqliteMap();
      final fromSqlite = StudentRating.fromSqliteMap(sqliteMap);
      expect(fromSqlite.stars, 4);
      expect(fromSqlite.isFromCache, isTrue);
    });

    test(
        'saveRating is rejected as an independent operation without local mutation',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseRatingsRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      await expectLater(
        repo.saveRating(actor: _actor(), rating: _rating()),
        throwsA(isA<InvalidRatingDataException>()),
      );
      expect(db.transactionCount, 0);
      expect(db.insertedRows, isEmpty);
    });

    test('updateRating is rejected as an independent operation without local mutation',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseRatingsRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      await expectLater(
        repo.updateRating(actor: _actor(), rating: _rating(stars: 3)),
        throwsA(isA<InvalidRatingDataException>()),
      );
      expect(db.transactionCount, 0);
      expect(db.insertedRows, isEmpty);
    });

    test(
        'fetches ratings for session and student from local_ratings on network error',
        () async {
      final db = _FakeDatabase()..queryResult = [_rating().toSqliteMap()];
      final repo = SupabaseRatingsRepository(
        supabase: _ThrowingSupabaseClient(Exception('socket timeout')),
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      final bySession = await repo.fetchRatingsForSession(
          user: _actor(), sessionId: 'sess-1');
      final byStudent =
          await repo.fetchRatingsForStudent(user: _actor(), studentId: 'stu-1');

      expect(bySession, hasLength(1));
      expect(bySession.first.isFromCache, isTrue);
      expect(byStudent, hasLength(1));
      expect(byStudent.first.isFromCache, isTrue);
    });

    test('does not treat PostgrestException as offline error', () async {
      final db = _FakeDatabase();
      final client = _ThrowingSupabaseClient(
        const PostgrestException(message: 'permission denied', code: '42501'),
        currentUser: _supabaseUser('u-1'),
      );
      final repo = SupabaseRatingsRepository(
        supabase: client,
        localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
      );

      await expectLater(
        repo.fetchRatingsForSession(user: _actor(), sessionId: 'sess-1'),
        throwsA(isA<PostgrestException>()),
      );

      final identity = const SyncIdentity('u-1', canSyncRemotely: true);
      final quranService = QuranWarshService(
        assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
      );
      final compositeRepo = SupabaseMemorizationRepository(
        supabase: client,
        localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(_FakeDatabase()), 'u-1'),
        quranService: quranService,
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
      );

      await expectLater(
        compositeRepo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _memorization(),
          rating: _rating(),
        ),
        throwsA(isA<UnauthorizedMemorizationActionException>()),
      );
    });
  });
}
