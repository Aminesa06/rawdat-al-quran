import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/features/account/presentation/my_account_screen.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile _profile;

  @override
  Future<AuthState> restoreSession() async => AuthState.authenticated(_profile);
}

class _FakeGroupsRepo implements GroupsRepository {
  _FakeGroupsRepo(this._groups);

  final List<SchoolGroup> _groups;

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async =>
      _groups;

  @override
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async =>
      _groups;

  @override
  Future<SchoolGroup> createGroup({
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  }) =>
      throw const OfflineOperationException(
          'يتطلب إنشاء الفوج اتصالاً بالإنترنت.');

  @override
  Future<SchoolGroup> updateGroup({
    required String groupId,
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  }) =>
      throw const OfflineOperationException(
          'يتطلب تعديل الفوج اتصالاً بالإنترنت.');

  @override
  Future<List<AssignableInstructor>> searchAssignableInstructors({
    required String groupId,
    String query = '',
  }) async =>
      const [];

  @override
  Future<void> assignInstructor({
    required String groupId,
    required String instructorId,
    InstructorRoleType roleType = InstructorRoleType.primary,
  }) async {}

  @override
  Future<void> removeInstructor({
    required String groupId,
    required String instructorId,
  }) async {}

  @override
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(
          String groupId) async =>
      const [];

  @override
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async => const [];
}

UserProfile _actor(UserRole role, {String id = 'test-user'}) => UserProfile(
      id: id,
      username: 'test-user',
      fullName: 'Test User',
      role: role,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Step 3.1.2 Models & SQLite v2', () {
    test('SchoolGroup and GroupInstructor convert JSON and SQLite maps', () {
      final now = DateTime.utc(2026, 12, 18);
      final group = SchoolGroup.fromJson({
        'id': 'b0000001-0000-0000-0000-000000000001',
        'name': 'فوج الإمام نافع',
        'gender': 'male',
        'secondary_supervisor_id': 'a0000003-0000-0000-0000-000000000003',
        'updated_at': now.toIso8601String(),
      });
      expect(group.gender, GroupGender.male);
      final restored = SchoolGroup.fromSqliteMap(group.toSqliteMap());
      expect(restored.name, 'فوج الإمام نافع');
      expect(restored.isFromCache, isTrue);

      final gi = GroupInstructor.fromJson({
        'group_id': group.id,
        'instructor_id': 'a0000004-0000-0000-0000-000000000004',
        'role_type': 'assistant',
        'assigned_at': now.toIso8601String(),
      });
      expect(gi.roleType, InstructorRoleType.assistant);
      expect(GroupInstructor.fromSqliteMap(gi.toSqliteMap()).roleType,
          InstructorRoleType.assistant);
    });

    test(
        'LocalDatabase schemaVersion is 7 and upgrade statements include owner-scoped cache migrations',
        () {
      expect(LocalDatabase.schemaVersion, 7);
      final upgradeV1ToV2Sql = LocalDatabase.upgradeV1ToV2Statements.join('\n');
      expect(upgradeV1ToV2Sql,
          contains('CREATE TABLE IF NOT EXISTS local_group_instructors'));

      final upgradeV2ToV3Sql = LocalDatabase.upgradeV2ToV3Statements.join('\n');
      expect(upgradeV2ToV3Sql,
          contains('CREATE TABLE IF NOT EXISTS local_weekly_schedules'));
      expect(
          upgradeV2ToV3Sql,
          contains(
              'ALTER TABLE local_sessions ADD COLUMN weekly_schedule_id TEXT'));
    });

    test('SupabaseGroupsRepository rejects write operations when offline',
        () async {
      final repo = SupabaseGroupsRepository(
        supabase: null,
        localDatabase: ScopedLocalDatabase(
          LocalDatabase.instance,
          'test-user',
        ),
      );
      expect(
        () => repo.createGroup(name: 'فوج', gender: GroupGender.male),
        throwsA(isA<OfflineOperationException>()),
      );
    });

    test('Groups reads use owner-scoped SQLite cache when offline',
        () async {
      final ownerId = 'offline-groups-owner';
      final otherUserId = 'offline-groups-other';
      final ownerDb = ScopedLocalDatabase(LocalDatabase.instance, ownerId);
      final otherDb = ScopedLocalDatabase(LocalDatabase.instance, otherUserId);
      final cachedGroup = SchoolGroup(
        id: 'offline-cache-group-owner',
        name: 'فوج الكاش المحلي',
        gender: GroupGender.male,
        updatedAt: DateTime.utc(2026, 12, 18),
        isFromCache: true,
      );
      await ownerDb.insert('local_groups', cachedGroup.toSqliteMap());

      final repo = SupabaseGroupsRepository(
        supabase: null,
        localDatabase: ownerDb,
      );
      final ownerRows = await repo.fetchGroupsForUser(
        _actor(UserRole.admin, id: ownerId),
      );
      expect(ownerRows.map((group) => group.id), contains(cachedGroup.id));

      final otherRepo = SupabaseGroupsRepository(
        supabase: null,
        localDatabase: otherDb,
      );
      final otherRows = await otherRepo.fetchGroupsForUser(
        _actor(UserRole.admin, id: otherUserId),
      );
      expect(otherRows, isEmpty);

      expect(
        () => otherRepo.createGroup(name: 'غير مسموح', gender: GroupGender.male),
        throwsA(isA<OfflineOperationException>()),
      );
      await ownerDb.delete('local_groups', where: 'id = ?', whereArgs: [cachedGroup.id]);
    });
  });

  group('Step 3.1.2 MyAccountScreen Assigned Groups', () {
    testWidgets('displays assigned groups for instructor', (tester) async {
      final instructor = UserProfile(
        id: 'a0000004-0000-0000-0000-000000000004',
        username: 'inst_1',
        fullName: 'عبد الرحمن بوعلام',
        role: UserRole.instructor,
        isActive: true,
        sessionVersion: 1,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      final fakeGroups = [
        SchoolGroup(
          id: 'b0000001-0000-0000-0000-000000000001',
          name: 'فوج الإمام نافع',
          gender: GroupGender.male,
          updatedAt: DateTime.utc(2026, 12, 18),
          isFromCache: true,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(instructor)),
          groupsRepositoryProvider
              .overrideWithValue(_FakeGroupsRepo(fakeGroups)),
        ],
      );
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: MyAccountScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الأفواج المسندة'), findsOneWidget);
      expect(find.text('فوج الإمام نافع'), findsOneWidget);
      expect(find.text('ذكور · نسخة محلية'), findsOneWidget);
    });
  });
}
