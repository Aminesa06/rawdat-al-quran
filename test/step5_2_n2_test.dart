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

  final List<({String table, String? where, List<Object?>? whereArgs})>
      deleteCalls = [];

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
  int transactionCount = 0;
  bool throwOnTransaction = false;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) async {
    transactionCount++;
    if (throwOnTransaction) {
      throw Exception('sqlite disk full');
    }
    return action(_FakeTransaction(this));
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
  PostgrestFilterBuilder<T> rpc<T>(String fn,
          {Map<String, dynamic>? params, dynamic get = false}) =>
      throw _error;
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

DirectWriteGuard _guard(SupabaseClient client) {
  const identity = SyncIdentity('u-1', canSyncRemotely: true);
  return DirectWriteGuard(
    authState: app_auth.AuthState.authenticated(_actor()),
    supabase: client,
    syncIdentity: identity,
  );
}

DirectWriteGuard _offlineGuard() => DirectWriteGuard(
      authState: app_auth.AuthState.authenticated(_actor()),
      supabase: null,
      syncIdentity: const SyncIdentity('u-1'),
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

MemorizationRecord _mem(
        {int surah = 114, int from = 1, int to = 6, int page = 604}) =>
    MemorizationRecord(
      id: 'mem-1',
      sessionId: 'sess-1',
      studentId: 'stu-1',
      surahNumber: surah,
      ayahFrom: from,
      ayahTo: to,
      pageNumber: page,
      recordedBy: 'u-1',
      recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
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

void main() {
  final quranService = QuranWarshService(
    assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
  );

  group('Step 5.2-N2 saveMemorizationWithRating', () {
    test(
        'saves memorization and rating with two sync_queue entries in one SQLite transaction when offline',
        () async {
      final db = _FakeDatabase();
      final repo = SupabaseMemorizationRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        directWriteGuard: _offlineGuard(),
      );

      final result = await repo.saveMemorizationWithRating(
        actor: _actor(),
        memorization: _mem(),
        rating: _rating(stars: 5),
      );

      expect(db.transactionCount, 1);
      expect(result.memorization.syncStatus, 'pending');
      expect(result.rating.syncStatus, 'pending');
      expect(
          db.insertedRows.any((r) => r.table == 'local_memorization'), isTrue);
      expect(db.insertedRows.any((r) => r.table == 'local_ratings'), isTrue);
      expect(
        db.insertedRows.where((r) => r.table == 'sync_queue').length,
        2,
      );
    });

    test('falls back to pending local result on network error', () async {
      final db = _FakeDatabase();
      final client = _ThrowingSupabaseClient(
        Exception('socket timeout'),
        currentUser: _supabaseUser('u-1'),
      );
      const identity = SyncIdentity('u-1', canSyncRemotely: true);
      final repo = SupabaseMemorizationRepository(
        supabase: client,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        syncIdentity: identity,
        directWriteGuard: _guard(client),
      );

      final result = await repo.saveMemorizationWithRating(
        actor: _actor(),
        memorization: _mem(),
        rating: _rating(stars: 4),
      );

      expect(result.memorization.isFromCache, isTrue);
      expect(result.rating.isFromCache, isTrue);
      expect(result.rating.stars, 4);
    });

    test(
        'maps PostgrestException 42501 to UnauthorizedMemorizationActionException',
        () async {
      final db = _FakeDatabase();
      final client = _ThrowingSupabaseClient(
        const PostgrestException(message: 'permission denied', code: '42501'),
        currentUser: _supabaseUser('u-1'),
      );
      const identity = SyncIdentity('u-1', canSyncRemotely: true);
      final repo = SupabaseMemorizationRepository(
         supabase: client,
         syncIdentity: identity,
         directWriteGuard: _guard(client),
       localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _mem(),
          rating: _rating(stars: 5),
        ),
        throwsA(isA<UnauthorizedMemorizationActionException>()),
      );
      expect(db.deleteCalls, isEmpty);
    });

    test('does not persist partial records when local SQLite transaction fails',
        () async {
      final db = _FakeDatabase()..throwOnTransaction = true;
      final repo = SupabaseMemorizationRepository(
        supabase: null,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
        directWriteGuard: _offlineGuard(),
      );

      await expectLater(
        repo.saveMemorizationWithRating(
          actor: _actor(),
          memorization: _mem(),
          rating: _rating(stars: 5),
        ),
        throwsException,
      );
      expect(db.insertedRows, isEmpty);
    });

    test('validates memorization data before writing to SQLite', () async {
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
          memorization: _mem(from: 5, to: 2),
          rating: _rating(stars: 5),
        ),
        throwsA(isA<InvalidMemorizationDataException>()),
      );
      expect(db.transactionCount, 0);
    });

    test(
        'updates local records to synced and deletes sync_queue entries after RPC succeeds',
        () async {
      final db = _FakeDatabase();
      var rpcCalls = 0;
      String? calledFn;
      Map<String, dynamic>? calledParams;
      var deletesBeforeRpc = 0;
      final client = _ThrowingSupabaseClient(
        Exception('rpcCaller should be used'),
        currentUser: _supabaseUser('u-1'),
      );
      const identity = SyncIdentity('u-1', canSyncRemotely: true);

      final repo = SupabaseMemorizationRepository(
         supabase: client,
      localDatabase: ScopedLocalDatabase(_FakeLocalDatabase(db), 'u-1'),
        quranService: quranService,
         syncIdentity: identity,
         directWriteGuard: _guard(client),
        rpcCaller: (fn, params) async {
          rpcCalls++;
          calledFn = fn;
          calledParams = params;
          deletesBeforeRpc = db.deleteCalls.length;
          return {
            'memorization': _mem().toJson(),
            'rating': _rating(stars: 5).toJson(),
          };
        },
      );

      final result = await repo.saveMemorizationWithRating(
        actor: _actor(),
        memorization: _mem(),
        rating: _rating(stars: 5),
      );

      expect(rpcCalls, 1);
      expect(calledFn, 'save_memorization_with_rating');
      expect(calledParams?['p_stars'], 5);
      expect(deletesBeforeRpc, 0);
      expect(result.memorization.syncStatus, 'synced');
      expect(result.rating.syncStatus, 'synced');
      expect(
        db.insertedRows.any((r) =>
            r.table == 'local_memorization' &&
            r.values['sync_status'] == 'synced'),
        isTrue,
      );
      expect(
        db.insertedRows.any((r) =>
            r.table == 'local_ratings' && r.values['sync_status'] == 'synced'),
        isTrue,
      );
      expect(db.deleteCalls.any((d) => d.table == 'sync_queue'), isTrue);
    });
  });
}
