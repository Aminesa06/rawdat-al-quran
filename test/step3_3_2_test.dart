import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart' as app_auth;
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/students/data/supabase_students_repository.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

UserProfile _actor(UserRole role,
        {String id = 'a0000001-0000-0000-0000-000000000001'}) => UserProfile(
      id: id,
      username: 'u_${role.dbValue}',
      fullName: 'مستخدم ${role.dbValue}',
      role: role,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

class _FakeSupabaseClient extends Fake implements SupabaseClient {
  _FakeSupabaseClient(User user) : _auth = _FakeGoTrueClient(user);

  final GoTrueClient _auth;

  @override
  GoTrueClient get auth => _auth;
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

DirectWriteGuard _guard(SupabaseClient client, UserProfile actor) =>
    DirectWriteGuard(
      authState: app_auth.AuthState.authenticated(actor),
      supabase: client,
      syncIdentity: SyncIdentity(actor.id, canSyncRemotely: true),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final scopedDatabase = ScopedLocalDatabase(
      LocalDatabase.instance, 'a0000001-0000-0000-0000-000000000001');
  group('Step 3.3.2 Student Models', () {
    test('Student converts JSON and SQLite map and computes age accurately',
        () {
      final s = Student.fromJson({
        'id': 'c0000001-0000-0000-0000-000000000001',
        'student_code': 'STU-000001',
        'first_name': 'يوسف',
        'last_name': 'بن عيسى',
        'birth_date': '2015-05-10',
        'guardian_name': 'عيسى',
        'guardian_phone': '0550112233',
        'group_id': 'b0000001-0000-0000-0000-000000000001',
        'is_active': true,
        'updated_at': '2026-12-18T10:00:00Z',
      });

      expect(s.fullName, 'يوسف بن عيسى');
      expect(s.calculateAgeAt(DateTime(2026, 5, 9)), 10);
      expect(s.calculateAgeAt(DateTime(2026, 5, 10)), 11);

      final restored = Student.fromSqliteMap(s.toSqliteMap());
      expect(restored.studentCode, 'STU-000001');
      expect(restored.isFromCache, isTrue);
    });

    test('StudentTransfer and StudentHistoryEntry parse JSON', () {
      final t = StudentTransfer.fromJson({
        'id': 't-1',
        'student_id': 's-1',
        'from_group_id': 'g-1',
        'to_group_id': 'g-2',
        'transferred_by': 'a-1',
        'transferred_at': '2026-12-18T10:00:00Z',
      });
      expect(t.toGroupId, 'g-2');

      final h = StudentHistoryEntry.fromJson({
        'id': 'h-1',
        'student_id': 's-1',
        'snapshot': {'first_name': 'يوسف'},
        'change_type': 'update',
        'changed_by': 'a-1',
        'changed_at': '2026-12-18T10:00:00Z',
      });
      expect(h.snapshot['first_name'], 'يوسف');
    });
  });

  group('Step 3.3.2 StudentsRepository Permissions & Offline', () {
    final repo = SupabaseStudentsRepository(
      supabase: null,
      localDatabase: scopedDatabase,
    );

    test(
        'instructor cannot create, update, deactivate, transfer, or delete student',
        () async {
      final inst = _actor(UserRole.instructor);
      expect(
        () => repo.createStudent(
          actor: inst,
          firstName: 'أحمد',
          lastName: 'علي',
          birthDate: DateTime(2015, 1, 1),
          guardianName: 'علي',
          guardianPhone: '0550112233',
          groupId: 'g-1',
        ),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
      expect(
        () => repo.setStudentActive(
            actor: inst, studentId: 's-1', isActive: false),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
      expect(
        () => repo.transferStudent(
            actor: inst, studentId: 's-1', toGroupId: 'g-2'),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
    });

    test('non-admin cannot delete student permanently', () async {
      final mainSup = _actor(UserRole.mainSupervisor);
      expect(
        () => repo.deleteStudentPermanently(actor: mainSup, studentId: 's-1'),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
    });

    test(
        'admin and secondary_supervisor transferStudent require internet connection',
        () async {
      final admin = _actor(UserRole.admin);
      final secSup = _actor(UserRole.secondarySupervisor);
      expect(
        () => repo.deleteStudentPermanently(actor: admin, studentId: 's-1'),
        throwsA(isA<OfflineOperationException>()),
      );
      expect(
        () => repo.transferStudent(
            actor: admin, studentId: 's-1', toGroupId: 'g-2'),
        throwsA(isA<OfflineOperationException>()),
      );
      expect(
        () => repo.transferStudent(
            actor: secSup, studentId: 's-1', toGroupId: 'g-2'),
        throwsA(isA<OfflineOperationException>()),
      );
    });

    test('Students reads use owner-scoped SQLite cache when offline',
        () async {
      final ownerId = _actor(UserRole.admin).id;
      final otherId = 'a0000002-0000-0000-0000-000000000002';
      final ownerScope = ScopedLocalDatabase(LocalDatabase.instance, ownerId);
      final otherScope = ScopedLocalDatabase(LocalDatabase.instance, otherId);
      final instructorId = 'a0000004-0000-0000-0000-000000000004';
      const groupId = 'b0000001-0000-0000-0000-000000000001';
      final student = Student.fromJson({
        'id': 'c0000001-0000-0000-0000-000000000001',
        'student_code': 'STU-000001',
        'first_name': 'يوسف',
        'last_name': 'بن عيسى',
        'birth_date': '2015-05-10',
        'guardian_name': 'عيسى',
        'guardian_phone': '0550112233',
        'group_id': groupId,
        'is_active': true,
        'updated_at': '2026-12-18T10:00:00Z',
      });
      await ownerScope.insert('local_students', student.toSqliteMap());
      await ownerScope.insert('local_group_instructors', {
        'group_id': groupId,
        'instructor_id': instructorId,
        'role_type': 'primary',
        'assigned_at': '2026-12-18T10:00:00Z',
      });

      final repo = SupabaseStudentsRepository(
        supabase: null,
        localDatabase: ownerScope,
      );
      final adminRows = await repo.fetchStudents(user: _actor(UserRole.admin));
      expect(adminRows.map((row) => row.id), contains(student.id));

      final instructorRows = await repo.fetchStudents(
        user: _actor(UserRole.instructor, id: instructorId),
      );
      expect(instructorRows.map((row) => row.id), contains(student.id));

      final otherRepo = SupabaseStudentsRepository(
        supabase: null,
        localDatabase: otherScope,
      );
      expect(
        await otherRepo.fetchStudents(user: _actor(UserRole.admin, id: otherId)),
        isEmpty,
      );

      expect(
        () => repo.createStudent(
          actor: _actor(UserRole.admin),
          firstName: 'غير متصل',
          lastName: 'اختبار',
          birthDate: DateTime(2015),
          guardianName: 'ولي',
          guardianPhone: '0550112233',
          groupId: groupId,
        ),
        throwsA(isA<OfflineOperationException>()),
      );
      await ownerScope.delete('local_students', where: 'id = ?', whereArgs: [student.id]);
      await ownerScope.delete('local_group_instructors', where: 'group_id = ?', whereArgs: [groupId]);
    });

    test('secondary group assignment is rejected before remote write when out of scope',
        () async {
      final secSup = _actor(UserRole.secondarySupervisor);
      final client = _FakeSupabaseClient(_supabaseUser(secSup.id));
      final repo = SupabaseGroupsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _guard(client, secSup),
        secondaryGroupScopeChecker: (_) async => false,
      );

      await expectLater(
        () => repo.assignInstructor(
          groupId: 'group-out-of-scope',
          instructorId: 'instructor-1',
        ),
        throwsA(isA<UnauthorizedGroupActionException>()),
      );
    });
  });

  group('Step 3.3.2.2 Search & Atomic Transfer Cache Behavior', () {
    final sampleRows = [
      {
        'id': 'c0000001-0000-0000-0000-000000000001',
        'student_code': 'STU-000001',
        'first_name': 'يوسف',
        'last_name': 'بن عيسى',
        'birth_date': '2015-05-10',
        'guardian_name': 'عيسى',
        'guardian_phone': '0550112233',
        'group_id': 'b0000001-0000-0000-0000-000000000001',
        'is_active': true,
        'updated_at': '2026-12-18T10:00:00Z',
      },
      {
        'id': 'c0000002-0000-0000-0000-000000000002',
        'student_code': 'STU-000002',
        'first_name': 'أنس',
        'last_name': 'بوزيد',
        'birth_date': '2016-01-01',
        'guardian_name': 'زيد',
        'guardian_phone': '0550445566',
        'group_id': 'b0000001-0000-0000-0000-000000000001',
        'is_active': true,
        'updated_at': '2026-12-18T10:00:00Z',
      },
    ];

    test(
        'searches students by name, by STU-XXXXXX code, and returns empty when no match',
        () async {
      final repo = SupabaseStudentsRepository(
        supabase: null,
        localDatabase: scopedDatabase,
        remoteStudentsFetcher: () async => sampleRows,
        studentsCacheWriter: (_) async {},
      );
      final admin = _actor(UserRole.admin);

      final byName = await repo.fetchStudents(user: admin, query: 'يوسف');
      expect(byName.length, 1);
      expect(byName.first.studentCode, 'STU-000001');

      final byCode = await repo.fetchStudents(user: admin, query: 'STU-000002');
      expect(byCode.length, 1);
      expect(byCode.first.firstName, 'أنس');

      final empty = await repo.fetchStudents(user: admin, query: 'غير موجود');
      expect(empty, isEmpty);
    });

    test(
        'transferStudent does NOT update local cache when RPC fails (e.g. unauthorized group)',
        () async {
      var cacheWrites = 0;
      final secSup = _actor(UserRole.secondarySupervisor);
      final client = _FakeSupabaseClient(_supabaseUser(secSup.id));
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _guard(client, secSup),
        studentsCacheWriter: (_) async => cacheWrites++,
        transferRpcCaller: (_, __, ___) async => throw Exception(
            'Secondary supervisor must be assigned to both source and target groups'),
      );

      await expectLater(
        () => repo.transferStudent(
            actor: secSup, studentId: 's-1', toGroupId: 'g-unassigned'),
        throwsException,
      );
      expect(cacheWrites, 0);
    });

    test('transferStudent updates local cache ONLY after RPC succeeds',
        () async {
      final cachedStudents = <Student>[];
      final admin = _actor(UserRole.admin);
      final client = _FakeSupabaseClient(_supabaseUser(admin.id));
      final repo = SupabaseStudentsRepository(
        supabase: client,
        localDatabase: scopedDatabase,
        directWriteGuard: _guard(client, admin),
        studentsCacheWriter: (list) async => cachedStudents.addAll(list),
        transferRpcCaller: (studentId, toGroupId, _) async => {
          ...sampleRows.first,
          'group_id': toGroupId,
        },
      );

      final updated = await repo.transferStudent(
        actor: admin,
        studentId: 'c0000001-0000-0000-0000-000000000001',
        toGroupId: 'b0000002-0000-0000-0000-000000000002',
      );

      expect(updated.groupId, 'b0000002-0000-0000-0000-000000000002');
      expect(cachedStudents.length, 1);
      expect(
          cachedStudents.first.groupId, 'b0000002-0000-0000-0000-000000000002');
    });
  });
}
