import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/schedules/data/supabase_schedules_repository.dart';
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
import 'package:rawdat_al_quran/features/schedules/domain/schedules_repository.dart';
import 'package:rawdat_al_quran/features/schedules/domain/weekly_schedule.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/schedules_providers.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/session_form_screen.dart';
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

class _FakeManageSchedulesRepo implements SchedulesRepository {
  _FakeManageSchedulesRepo({
    this.schedule,
    this.sessions = const [],
    this.onCreateSession,
    this.onUpdateSession,
    this.onDeleteSession,
  });

  final WeeklySchedule? schedule;
  final List<GroupSession> sessions;
  final Future<GroupSession> Function()? onCreateSession;
  final Future<GroupSession> Function(String sessionId)? onUpdateSession;
  final Future<void> Function(String sessionId)? onDeleteSession;

  @override
  Future<WeeklySchedule?> fetchWeeklySchedule(
          {required UserProfile user,
          required String groupId,
          required DateTime weekStartDate}) async =>
      schedule;

  @override
  Future<List<GroupSession>> fetchSessionsBySchedule(
          {required UserProfile user,
          required String weeklyScheduleId}) async =>
      sessions;

  @override
  Future<List<GroupSession>> fetchGroupSessionsInRange(
          {required UserProfile user,
          required String groupId,
          required DateTime fromDate,
          required DateTime toDate}) async =>
      sessions;

  @override
  Future<WeeklySchedule> createWeeklySchedule(
          {required UserProfile actor,
          required String groupId,
          required DateTime weekStartDate,
          String? copiedFromWeekId}) =>
      throw UnimplementedError();

  @override
  Future<GroupSession> createSession({
    required UserProfile actor,
    String? weeklyScheduleId,
    required String groupId,
    required SessionType sessionType,
    required SessionAllowedOps allowedOps,
    required DateTime sessionDate,
    required String startTime,
    required String endTime,
    bool isExceptional = false,
  }) async {
    if (onCreateSession != null) return onCreateSession!();
    return sessions.first;
  }

  @override
  Future<GroupSession> updateSession({
    required UserProfile actor,
    required String sessionId,
    required SessionType sessionType,
    required SessionAllowedOps allowedOps,
    required DateTime sessionDate,
    required String startTime,
    required String endTime,
    required bool isExceptional,
  }) async {
    if (onUpdateSession != null) return onUpdateSession!(sessionId);
    return sessions.first;
  }

  @override
  Future<void> deleteSession(
      {required UserProfile actor, required String sessionId}) async {
    if (onDeleteSession != null) return onDeleteSession!(sessionId);
  }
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

  final weekStart = DateTime(2026, 12, 19);
  final schedule = WeeklySchedule(
    id: 'ws-1',
    groupId: 'g1',
    weekStartDate: weekStart,
    createdBy: 'u-1',
    createdAt: DateTime.utc(2026, 12, 18),
  );
  final session = GroupSession(
    id: 's-1',
    weeklyScheduleId: 'ws-1',
    groupId: 'g1',
    sessionType: SessionType.memorization,
    allowedOps: const SessionAllowedOps(),
    sessionDate: DateTime(2026, 12, 20),
    startTime: '08:00:00',
    endTime: '10:00:00',
    isExceptional: false,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 4.1.6-B Session Form & Management', () {
    testWidgets('creates session and shows conflict error from repository',
        (tester) async {
      var createCalls = 0;
      final repo = _FakeManageSchedulesRepo(
        onCreateSession: () async {
          createCalls++;
          throw const ScheduleConflictException(
            'يتعارض وقت الحصة مع حصة أخرى مسجلة لنفس الفوج.',
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: SessionFormScreen(
              actor: _user(UserRole.admin),
              groups: groups,
              initialGroupId: 'g1',
              weeklyScheduleId: 'ws-1',
              initialDate: weekStart,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('حفظ الحصة'),
        200,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('حفظ الحصة'));
      await tester.pumpAndSettle();

      expect(createCalls, 1);
      expect(
        find.text('يتعارض وقت الحصة مع حصة أخرى مسجلة لنفس الفوج.'),
        findsOneWidget,
      );
    });

    testWidgets('edits existing session and pops true on success',
        (tester) async {
      String? updatedId;
      final repo = _FakeManageSchedulesRepo(
        sessions: [session],
        onUpdateSession: (id) async {
          updatedId = id;
          return session;
        },
      );

      final container = ProviderContainer(
        overrides: [
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: SessionFormScreen(
              actor: _user(UserRole.secondarySupervisor),
              groups: groups,
              initialGroupId: 'g1',
              weeklyScheduleId: 'ws-1',
              existingSession: session,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تعديل حصة'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('حفظ التعديلات'),
        200,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(find.text('حفظ التعديلات'));
      await tester.pumpAndSettle();

      expect(updatedId, 's-1');
    });

    testWidgets('deletes session after confirmation dialog', (tester) async {
      String? deletedId;
      final repo = _FakeManageSchedulesRepo(
        schedule: schedule,
        sessions: [session],
        onDeleteSession: (id) async {
          deletedId = id;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.mainSupervisor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('حذف الحصة'));
      await tester.pumpAndSettle();

      expect(find.text('تأكيد الحذف'), findsOneWidget);
      await tester.tap(find.text('تأكيد الحذف'));
      await tester.pumpAndSettle();

      expect(deletedId, 's-1');
      expect(find.text('تم حذف الحصة بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('disables management actions when data is from cache',
        (tester) async {
      final cachedSchedule = WeeklySchedule(
        id: 'ws-1',
        groupId: 'g1',
        weekStartDate: weekStart,
        createdBy: 'u-1',
        createdAt: DateTime.utc(2026, 12, 18),
        isFromCache: true,
      );
      final repo = _FakeManageSchedulesRepo(
        schedule: cachedSchedule,
        sessions: [session],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('تعديل الحصة'), findsNothing);
      expect(find.byTooltip('حذف الحصة'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('hides edit and delete actions for instructor', (tester) async {
      final repo = _FakeManageSchedulesRepo(
        schedule: schedule,
        sessions: [session],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('تعديل الحصة'), findsNothing);
      expect(find.byTooltip('حذف الحصة'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
