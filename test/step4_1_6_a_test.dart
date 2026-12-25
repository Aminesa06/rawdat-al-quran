import 'dart:async';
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
  _FakeSchedulesRepo({
    this.onFetchWeeklySchedule,
    this.onFetchSessionsBySchedule,
    this.onFetchGroupSessionsInRange,
  });

  final Future<WeeklySchedule?> Function(
      String groupId, DateTime weekStartDate)? onFetchWeeklySchedule;
  final Future<List<GroupSession>> Function(String weeklyScheduleId)?
      onFetchSessionsBySchedule;
  final Future<List<GroupSession>> Function(
      String groupId, DateTime from, DateTime to)? onFetchGroupSessionsInRange;

  @override
  Future<WeeklySchedule?> fetchWeeklySchedule({
    required UserProfile user,
    required String groupId,
    required DateTime weekStartDate,
  }) async {
    if (onFetchWeeklySchedule != null) {
      return onFetchWeeklySchedule!(groupId, weekStartDate);
    }
    return null;
  }

  @override
  Future<List<GroupSession>> fetchSessionsBySchedule({
    required UserProfile user,
    required String weeklyScheduleId,
  }) async {
    if (onFetchSessionsBySchedule != null) {
      return onFetchSessionsBySchedule!(weeklyScheduleId);
    }
    return const [];
  }

  @override
  Future<List<GroupSession>> fetchGroupSessionsInRange({
    required UserProfile user,
    required String groupId,
    required DateTime fromDate,
    required DateTime toDate,
  }) async {
    if (onFetchGroupSessionsInRange != null) {
      return onFetchGroupSessionsInRange!(groupId, fromDate, toDate);
    }
    return const [];
  }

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

  final weekStart = DateTime(2026, 12, 19); // Saturday

  group('Step 4.1.6-A WeeklyScheduleScreen', () {
    testWidgets('shows loading state while fetching weekly schedule',
        (tester) async {
      final completer = Completer<WeeklySchedule?>();
      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, __) => completer.future,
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
      await tester.pump();

      expect(find.text('الجدول الأسبوعي'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(null);
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('displays schedule sessions sorted by date and startTime',
        (tester) async {
      final schedule = WeeklySchedule(
        id: 'ws-1',
        groupId: 'g1',
        weekStartDate: weekStart,
        createdBy: 'u-1',
        createdAt: DateTime.utc(2026, 12, 18),
      );
      final sessions = [
        GroupSession(
          id: 's-late',
          weeklyScheduleId: 'ws-1',
          groupId: 'g1',
          sessionType: SessionType.activity,
          allowedOps: const SessionAllowedOps(memorization: false),
          sessionDate: DateTime(2026, 12, 21),
          startTime: '14:00:00',
          endTime: '15:00:00',
          isExceptional: true,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
        GroupSession(
          id: 's-early',
          weeklyScheduleId: 'ws-1',
          groupId: 'g1',
          sessionType: SessionType.memorization,
          allowedOps: const SessionAllowedOps(),
          sessionDate: DateTime(2026, 12, 20),
          startTime: '08:00:00',
          endTime: '10:00:00',
          isExceptional: false,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
      ];

      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, __) async => schedule,
        onFetchSessionsBySchedule: (_) async => sessions,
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

      expect(find.text('حفظ'), findsOneWidget);
      expect(find.text('نشاط'), findsOneWidget);
      expect(find.text('استثنائية'), findsOneWidget);

      final earlyY = tester.getTopLeft(find.text('حفظ')).dy;
      final lateY = tester.getTopLeft(find.text('نشاط')).dy;
      expect(earlyY, lessThan(lateY));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows empty schedule message when no weekly schedule exists',
        (tester) async {
      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, __) async => null,
        onFetchGroupSessionsInRange: (_, __, ___) async => const [],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.secondarySupervisor))),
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

      expect(
          find.text('لا يوجد جدول أسبوعي مسجل لهذا الأسبوع.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows error state and retries fetching weekly schedule',
        (tester) async {
      var calls = 0;
      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, __) async {
          calls++;
          if (calls == 1) {
            throw Exception('network error');
          }
          return null;
        },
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

      expect(find.text('تعذر تحميل الجدول الأسبوعي.'), findsOneWidget);
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(
          find.text('لا يوجد جدول أسبوعي مسجل لهذا الأسبوع.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows cached banner when schedule or sessions are from cache',
        (tester) async {
      final cachedSchedule = WeeklySchedule(
        id: 'ws-cached',
        groupId: 'g1',
        weekStartDate: weekStart,
        createdBy: 'u-1',
        createdAt: DateTime.utc(2026, 12, 18),
        isFromCache: true,
      );
      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, __) async => cachedSchedule,
        onFetchSessionsBySchedule: (_) async => const [],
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

      expect(
        find.text('يتم عرض البيانات من النسخة المحلية (وضع عدم الاتصال).'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'hides management actions for instructor and shows them for supervisors',
        (tester) async {
      final schedule = WeeklySchedule(
        id: 'ws-1',
        groupId: 'g1',
        weekStartDate: weekStart,
        createdBy: 'u-1',
        createdAt: DateTime.utc(2026, 12, 18),
      );
      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, __) async => schedule,
        onFetchSessionsBySchedule: (_) async => const [],
      );

      // Instructor: read-only
      final instructorContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(instructorContainer.dispose);
      await instructorContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: instructorContainer,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('إضافة حصة'), findsNothing);

      // Secondary supervisor: management actions visible
      final supervisorContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.secondarySupervisor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(supervisorContainer.dispose);
      await supervisorContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: supervisorContainer,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('إضافة حصة'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('navigates between weeks and fetches new week schedule',
        (tester) async {
      final fetchedWeeks = <DateTime>[];
      final repo = _FakeSchedulesRepo(
        onFetchWeeklySchedule: (_, date) async {
          fetchedWeeks.add(date);
          return null;
        },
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

      expect(find.text('الأسبوع: 2026-12-19 إلى 2026-12-25'), findsOneWidget);

      await tester.tap(find.byTooltip('الأسبوع التالي'));
      await tester.pumpAndSettle();
      expect(find.text('الأسبوع: 2026-12-26 إلى 2027-01-01'), findsOneWidget);

      await tester.tap(find.byTooltip('الأسبوع السابق'));
      await tester.pumpAndSettle();
      expect(find.text('الأسبوع: 2026-12-19 إلى 2026-12-25'), findsOneWidget);

      expect(fetchedWeeks, [
        DateTime(2026, 12, 19),
        DateTime(2026, 12, 26),
        DateTime(2026, 12, 19),
      ]);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
