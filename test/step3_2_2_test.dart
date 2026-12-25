import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/group_details_screen.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_list_screen.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile _profile;

  @override
  Future<AuthState> restoreSession() async => AuthState.authenticated(_profile);
}

class _FakeGroupsRepo implements GroupsRepository {
  _FakeGroupsRepo(this._groups, this._instructors);

  final List<SchoolGroup> _groups;
  final List<GroupInstructorDetail> _instructors;

  @override
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async =>
      _groups;

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async =>
      _groups;

  @override
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(
          String groupId) async =>
      _instructors.where((i) => i.groupId == groupId).toList();

  @override
  Future<SchoolGroup> createGroup(
          {required String name,
          required GroupGender gender,
          String? secondarySupervisorId}) =>
      throw UnimplementedError();

  @override
  Future<SchoolGroup> updateGroup(
          {required String groupId,
          required String name,
          required GroupGender gender,
          String? secondarySupervisorId}) =>
      throw UnimplementedError();

  @override
  Future<List<AssignableInstructor>> searchAssignableInstructors(
          {required String groupId, String query = ''}) async =>
      const [];

  @override
  Future<void> assignInstructor(
      {required String groupId,
      required String instructorId,
      InstructorRoleType roleType = InstructorRoleType.primary}) async {}

  @override
  Future<void> removeInstructor(
      {required String groupId, required String instructorId}) async {}

  @override
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async => const [];
}

UserProfile _user(UserRole role) => UserProfile(
      id: 'a0000001-0000-0000-0000-000000000001',
      username: 'u_${role.dbValue}',
      fullName: 'مستخدم ${role.dbValue}',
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

  group('Step 3.2.2 GroupsListScreen & GroupDetailsScreen', () {
    testWidgets(
        'shows cached banner and create button only for admin/main_supervisor',
        (tester) async {
      final groups = [
        SchoolGroup(
          id: 'b0000001-0000-0000-0000-000000000001',
          name: 'فوج الإمام نافع',
          gender: GroupGender.male,
          updatedAt: DateTime.utc(2026, 12, 18),
          isFromCache: true,
        ),
      ];

      // للأدمن: يظهر زر إنشاء فوج
      final adminContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider
              .overrideWithValue(_FakeGroupsRepo(groups, const [])),
        ],
      );
      addTearDown(adminContainer.dispose);
      await adminContainer
          .read(authControllerProvider.notifier)
          .restoreSession();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: adminContainer,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(body: GroupsListScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('فوج الإمام نافع'), findsOneWidget);
      expect(
          find.text('يتم عرض الأفواج من النسخة المحفوظة محلياً (دون اتصال).'),
          findsOneWidget);
      expect(find.text('إنشاء فوج'), findsOneWidget);

      // للمؤطر: لا يظهر زر إنشاء فوج
      final instContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider
              .overrideWithValue(_FakeGroupsRepo(groups, const [])),
        ],
      );
      addTearDown(instContainer.dispose);
      await instContainer
          .read(authControllerProvider.notifier)
          .restoreSession();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: instContainer,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(body: GroupsListScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('إنشاء فوج'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'GroupDetailsScreen shows instructors and blocks unauthorized groupId',
        (tester) async {
      final groups = [
        SchoolGroup(
          id: 'b0000001-0000-0000-0000-000000000001',
          name: 'فوج الإمام نافع',
          gender: GroupGender.male,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
      ];
      const instructors = [
        GroupInstructorDetail(
          groupId: 'b0000001-0000-0000-0000-000000000001',
          instructorId: 'a0000004-0000-0000-0000-000000000004',
          fullName: 'عبد الرحمن بوعلام',
          roleType: InstructorRoleType.primary,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider
              .overrideWithValue(_FakeGroupsRepo(groups, instructors)),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: GroupDetailsScreen(
                  groupId: 'b0000001-0000-0000-0000-000000000001'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('فوج الإمام نافع'), findsOneWidget);
      await tester.tap(find.text('المؤطّرون'));
      await tester.pumpAndSettle();
      expect(find.text('عبد الرحمن بوعلام'), findsOneWidget);

      // محاولة فتح فوج غير مسموح به
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: GroupDetailsScreen(groupId: 'forbidden-group'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('لا تملك صلاحية الوصول إلى هذا الفوج أو أنه غير موجود.'),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
