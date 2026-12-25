import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/app/router/app_router.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/maintenance_service.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/group_details_screen.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
import 'package:rawdat_al_quran/features/schedules/domain/schedules_repository.dart';
import 'package:rawdat_al_quran/features/schedules/domain/weekly_schedule.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/schedules_providers.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/weekly_schedule_screen.dart';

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
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async =>
      _groups;

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async =>
      _groups;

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
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(
          String groupId) async =>
      const [];

  @override
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async => const [];
}

class _FakeSchedulesRepo implements SchedulesRepository {
  @override
  Future<WeeklySchedule?> fetchWeeklySchedule(
          {required UserProfile user,
          required String groupId,
          required DateTime weekStartDate}) async =>
      null;

  @override
  Future<List<GroupSession>> fetchSessionsBySchedule(
          {required UserProfile user,
          required String weeklyScheduleId}) async =>
      const [];

  @override
  Future<List<GroupSession>> fetchGroupSessionsInRange(
          {required UserProfile user,
          required String groupId,
          required DateTime fromDate,
          required DateTime toDate}) async =>
      const [];

  @override
  Future<WeeklySchedule> createWeeklySchedule(
          {required UserProfile actor,
          required String groupId,
          required DateTime weekStartDate,
          String? copiedFromWeekId}) =>
      throw UnimplementedError();

  @override
  Future<GroupSession> createSession(
          {required UserProfile actor,
          String? weeklyScheduleId,
          required String groupId,
          required SessionType sessionType,
          required SessionAllowedOps allowedOps,
          required DateTime sessionDate,
          required String startTime,
          required String endTime,
          bool isExceptional = false}) =>
      throw UnimplementedError();

  @override
  Future<GroupSession> updateSession(
          {required UserProfile actor,
          required String sessionId,
          required SessionType sessionType,
          required SessionAllowedOps allowedOps,
          required DateTime sessionDate,
          required String startTime,
          required String endTime,
          required bool isExceptional}) =>
      throw UnimplementedError();

  @override
  Future<void> deleteSession(
          {required UserProfile actor, required String sessionId}) =>
      throw UnimplementedError();
}

UserProfile _user(UserRole role) => UserProfile(
      id: 'u-1',
      username: 'user_${role.dbValue}',
      fullName: 'مستخدم ${role.dbValue}',
      role: role,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final groups = [
    SchoolGroup(
      id: 'g1',
      name: 'فوج النور',
      gender: GroupGender.male,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  group('Step 4.1.6-C Schedule Navigation & GroupDetails Integration', () {
    testWidgets('secondarySupervisor schedule route opens WeeklyScheduleScreen',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.secondarySupervisor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(_FakeSchedulesRepo()),
          maintenanceConfigProvider.overrideWith(
            (ref) => const MaintenanceConfig(enabled: false, isKnown: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      router.go('/secondary-supervisor/schedule');
      await tester.pumpAndSettle();

      expect(find.byType(WeeklyScheduleScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'instructor schedule route opens WeeklyScheduleScreen in read-only mode',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(_FakeSchedulesRepo()),
          maintenanceConfigProvider.overrideWith(
            (ref) => const MaintenanceConfig(enabled: false, isKnown: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      router.go('/instructor/schedule');
      await tester.pumpAndSettle();

      expect(find.byType(WeeklyScheduleScreen), findsOneWidget);
      expect(find.text('إضافة حصة'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('GroupDetailsScreen program tab displays WeeklyScheduleScreen',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(_FakeSchedulesRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: GroupDetailsScreen(groupId: 'g1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('البرنامج'));
      await tester.pumpAndSettle();

      expect(find.byType(WeeklyScheduleScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
