import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart' as app_auth;
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/students/data/supabase_students_repository.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

class _FakePostgrestTransform<T> extends Fake
    implements PostgrestTransformBuilder<T> {
  _FakePostgrestTransform(this._value);
  final T _value;

  @override
  Future<R> then<R>(FutureOr<R> Function(T value) onValue,
      {Function? onError}) {
    return Future<T>.value(_value).then(onValue, onError: onError);
  }
}

class _FakePostgrestFilter<T> extends Fake
    implements PostgrestFilterBuilder<T> {
  _FakePostgrestFilter({
    required this.onEq,
    required this.onOrder,
    required this.onSingle,
    required this.listValue,
  });

  final void Function(String column, Object value) onEq;
  final void Function(String column, bool ascending) onOrder;
  final Map<String, dynamic> Function() onSingle;
  final T listValue;

  @override
  PostgrestFilterBuilder<T> eq(String column, Object value) {
    onEq(column, value);
    return this;
  }

  @override
  PostgrestTransformBuilder<T> order(
    String column, {
    bool ascending = false,
    bool nullsFirst = false,
    String? referencedTable,
  }) {
    onOrder(column, ascending);
    return _FakePostgrestTransform<T>(listValue);
  }

  @override
  PostgrestTransformBuilder<PostgrestList> select([String columns = '*']) {
    return _FakePostgrestTransform<PostgrestList>(const []);
  }

  @override
  Future<R> then<R>(FutureOr<R> Function(T value) onValue,
      {Function? onError}) {
    return Future<T>.value(listValue).then(onValue, onError: onError);
  }
}

class _FakeSingleFilter extends Fake
    implements PostgrestFilterBuilder<PostgrestList> {
  _FakeSingleFilter({
    required this.onEq,
    required this.onSingle,
  });

  final void Function(String column, Object value) onEq;
  final Map<String, dynamic> Function() onSingle;

  @override
  PostgrestFilterBuilder<PostgrestList> eq(String column, Object value) {
    onEq(column, value);
    return this;
  }

  @override
  PostgrestTransformBuilder<PostgrestList> select([String columns = '*']) {
    return _FakeSelectTransform(onSingle);
  }
}

class _FakeSelectTransform extends Fake
    implements PostgrestTransformBuilder<PostgrestList> {
  _FakeSelectTransform(this._onSingle);
  final Map<String, dynamic> Function() _onSingle;

  @override
  PostgrestTransformBuilder<PostgrestMap> single() {
    return _FakePostgrestTransform<PostgrestMap>(_onSingle());
  }
}

class _FakeQueryBuilder extends Fake implements SupabaseQueryBuilder {
  _FakeQueryBuilder(this._client);
  final _RecordingSupabaseClient _client;

  @override
  PostgrestFilterBuilder<PostgrestList> select([String columns = '*']) {
    return _FakePostgrestFilter<PostgrestList>(
      onEq: (c, v) => _client.eqCalls.add((column: c, value: v)),
      onOrder: (c, asc) => _client.orderCalls.add((column: c, ascending: asc)),
      onSingle: () => const {},
      listValue: _client.selectRows,
    );
  }

  @override
  PostgrestFilterBuilder<PostgrestList> insert(
    Object values, {
    bool defaultToNull = true,
  }) {
    _client.lastInsert = Map<String, dynamic>.from(values as Map);
    return _FakeSingleFilter(
      onEq: (c, v) => _client.eqCalls.add((column: c, value: v)),
      onSingle: () => _client.singleRow,
    );
  }

  @override
  PostgrestFilterBuilder<PostgrestList> update(Map<dynamic, dynamic> values) {
    _client.lastUpdate = Map<String, dynamic>.from(values);
    return _FakeSingleFilter(
      onEq: (c, v) => _client.eqCalls.add((column: c, value: v)),
      onSingle: () => _client.singleRow,
    );
  }

  @override
  PostgrestFilterBuilder<PostgrestList> delete() {
    _client.deleteCalled = true;
    return _FakePostgrestFilter<PostgrestList>(
      onEq: (c, v) => _client.eqCalls.add((column: c, value: v)),
      onOrder: (_, __) {},
      onSingle: () => const {},
      listValue: const [],
    );
  }
}

class _RecordingSupabaseClient extends Fake implements SupabaseClient {
  _RecordingSupabaseClient({
    required User? currentUser,
    this.selectRows = const [],
    this.singleRow = const {},
  }) : _auth = _FakeGoTrueClient(currentUser);

  final GoTrueClient _auth;
  final List<Map<String, dynamic>> selectRows;
  final Map<String, dynamic> singleRow;

  String? lastTable;
  Map<String, dynamic>? lastInsert;
  Map<String, dynamic>? lastUpdate;
  bool deleteCalled = false;
  final List<({String column, Object value})> eqCalls = [];
  final List<({String column, bool ascending})> orderCalls = [];

  @override
  GoTrueClient get auth => _auth;

  @override
  SupabaseQueryBuilder from(String table) {
    lastTable = table;
    return _FakeQueryBuilder(this);
  }
}

User _studentUser(String id) => User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-12-18T00:00:00.000Z',
    );

UserProfile _testProfile([String id = 'u-1']) => UserProfile(
      id: id,
      username: 'instructor_$id',
      fullName: 'مؤطر 1',
      role: UserRole.instructor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

DirectWriteGuard _authenticatedGuard(
  SupabaseClient client, {
  String userId = 'u-1',
}) {
  return DirectWriteGuard(
    authState: app_auth.AuthState.authenticated(_testProfile(userId)),
    supabase: client,
    syncIdentity: SyncIdentity(userId, canSyncRemotely: true),
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final scopedDatabase =
      ScopedLocalDatabase(LocalDatabase.instance, 'test-user');
  group('Step 5.3-B Student Notes Repository', () {
    test('rejects all note operations when offline (supabase == null)',
        () async {
      final authClient = _RecordingSupabaseClient(
        currentUser: _studentUser('u-1'),
      );
      final repo = SupabaseStudentsRepository(
        supabase: null,
        localDatabase: scopedDatabase,
        directWriteGuard: _authenticatedGuard(authClient),
      );

      await expectLater(
        repo.fetchStudentNotes('stu-1'),
        throwsA(isA<OfflineOperationException>()),
      );
      await expectLater(
        repo.addStudentNote(studentId: 'stu-1', content: 'ملاحظة'),
        throwsA(isA<OfflineOperationException>()),
      );
      await expectLater(
        repo.updateStudentNote(noteId: 'note-1', content: 'تعديل'),
        throwsA(isA<OfflineOperationException>()),
      );
      await expectLater(
        repo.deleteStudentNote('note-1'),
        throwsA(isA<OfflineOperationException>()),
      );
    });

    test(
        'addStudentNote rejects unauthenticated user without accepting external authorId',
        () async {
      final repo = SupabaseStudentsRepository(
        supabase: _ThrowingSupabaseClient(Exception('should not query')),
        localDatabase: scopedDatabase,
      );

      await expectLater(
        repo.addStudentNote(studentId: 'stu-1', content: 'ملاحظة'),
        throwsA(isA<DirectWriteGuardException>()),
      );
    });

    test(
        'maps PostgrestException 42501 to UnauthorizedStudentActionException on update and delete',
        () async {
      final fakeUser = User(
        id: 'u-1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-12-18T00:00:00.000Z',
      );
      final client = _ThrowingSupabaseClient(
        const PostgrestException(message: 'permission denied', code: '42501'),
        currentUser: fakeUser,
      );
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _authenticatedGuard(client),
      );

      await expectLater(
        repo.addStudentNote(studentId: 'stu-1', content: 'ملاحظة'),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
      await expectLater(
        repo.updateStudentNote(noteId: 'note-1', content: 'تعديل'),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
      await expectLater(
        repo.deleteStudentNote('note-1'),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
    });

    test(
        'fetchStudentNotes queries student_notes ordered by created_at descending',
        () async {
      final client = _RecordingSupabaseClient(
        currentUser: _studentUser('u-1'),
        selectRows: [
          {
            'id': 'n-2',
            'student_id': 'stu-1',
            'author_id': 'u-1',
            'content': 'ملاحظة أحدث',
            'created_at': '2026-12-18T12:00:00.000Z',
            'updated_at': '2026-12-18T12:00:00.000Z',
          },
          {
            'id': 'n-1',
            'student_id': 'stu-1',
            'author_id': 'u-1',
            'content': 'ملاحظة أقدم',
            'created_at': '2026-12-17T12:00:00.000Z',
            'updated_at': '2026-12-17T12:00:00.000Z',
          },
        ],
      );
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _authenticatedGuard(client),
      );

      final notes = await repo.fetchStudentNotes('stu-1');

      expect(client.lastTable, 'student_notes');
      expect(
          client.eqCalls
              .any((e) => e.column == 'student_id' && e.value == 'stu-1'),
          isTrue);
      expect(
          client.orderCalls
              .any((o) => o.column == 'created_at' && o.ascending == false),
          isTrue);
      expect(notes, hasLength(2));
      expect(notes.first.id, 'n-2');
    });

    test('addStudentNote uses auth.currentUser.id as author_id', () async {
      final fakeUser = User(
        id: 'u-auth-1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-12-18T00:00:00.000Z',
      );
      final client = _RecordingSupabaseClient(
        currentUser: fakeUser,
        singleRow: {
          'id': 'n-1',
          'student_id': 'stu-1',
          'author_id': 'u-auth-1',
          'content': 'ملاحظة جديدة',
          'created_at': '2026-12-18T12:00:00.000Z',
          'updated_at': '2026-12-18T12:00:00.000Z',
        },
      );
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _authenticatedGuard(client, userId: 'u-auth-1'),
      );

      final created = await repo.addStudentNote(
          studentId: 'stu-1', content: '  ملاحظة جديدة  ');

      expect(client.lastTable, 'student_notes');
      expect(client.lastInsert?['author_id'], 'u-auth-1');
      expect(client.lastInsert?['student_id'], 'stu-1');
      expect(client.lastInsert?['content'], 'ملاحظة جديدة');
      expect(created.authorId, 'u-auth-1');
    });

    test('updateStudentNote sends only content without author_id or student_id',
        () async {
      final client = _RecordingSupabaseClient(
        currentUser: _studentUser('u-1'),
        singleRow: {
          'id': 'n-1',
          'student_id': 'stu-1',
          'author_id': 'u-1',
          'content': 'محتوى محدث',
          'created_at': '2026-12-18T12:00:00.000Z',
          'updated_at': '2026-12-18T13:00:00.000Z',
        },
      );
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _authenticatedGuard(client),
      );

      final updated = await repo.updateStudentNote(
          noteId: 'n-1', content: '  محتوى محدث  ');

      expect(client.lastTable, 'student_notes');
      expect(client.lastUpdate, {'content': 'محتوى محدث'});
      expect(client.lastUpdate?.containsKey('author_id'), isFalse);
      expect(client.lastUpdate?.containsKey('student_id'), isFalse);
      expect(client.eqCalls.any((e) => e.column == 'id' && e.value == 'n-1'),
          isTrue);
      expect(updated.content, 'محتوى محدث');
    });

    test('deleteStudentNote executes delete on student_notes by id', () async {
      final client = _RecordingSupabaseClient(
        currentUser: _studentUser('u-1'),
      );
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _authenticatedGuard(client),
      );

      await repo.deleteStudentNote('n-1');

      expect(client.lastTable, 'student_notes');
      expect(client.deleteCalled, isTrue);
      expect(client.eqCalls.any((e) => e.column == 'id' && e.value == 'n-1'),
          isTrue);
    });
  });
}
