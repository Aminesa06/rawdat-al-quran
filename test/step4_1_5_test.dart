import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/network/supabase_provider.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/schedules/data/supabase_schedules_repository.dart';
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
import 'package:rawdat_al_quran/features/schedules/domain/schedules_repository.dart';
import 'package:rawdat_al_quran/features/schedules/domain/weekly_schedule.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/schedules_providers.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile? _profile;

  @override
  Future<AuthState> restoreSession() async {
    if (_profile == null) {
      return const AuthState.unauthenticated();
    }
    return AuthState.authenticated(_profile);
  }
}

class _FakeSchedulesRepo implements SchedulesRepository {
  _FakeSchedulesRepo({
    this.weeklyScheduleResult,
    this.sessionsByScheduleResult = const [],
    this.sessionsInRangeResult = const [],
    this.rangeError,
  });

  final WeeklySchedule? weeklyScheduleResult;
  final List<GroupSession> sessionsByScheduleResult;
  final List<GroupSession> sessionsInRangeResult;
  final Object? rangeError;

  int fetchWeeklyScheduleCalls = 0;
  int fetchSessionsByScheduleCalls = 0;
  int fetchGroupSessionsInRangeCalls = 0;

  String? lastGroupId;
  DateTime? lastWeekStartDate;
  String? lastWeeklyScheduleId;
  DateTime? lastFromDate;
  DateTime? lastToDate;
  String? lastUserId;

  @override
  Future<WeeklySchedule?> fetchWeeklySchedule({
    required UserProfile user,
    required String groupId,
    required DateTime weekStartDate,
  }) async {
    fetchWeeklyScheduleCalls++;
    lastUserId = user.id;
    lastGroupId = groupId;
    lastWeekStartDate = weekStartDate;
    return weeklyScheduleResult;
  }

  @override
  Future<List<GroupSession>> fetchSessionsBySchedule({
    required UserProfile user,
    required String weeklyScheduleId,
  }) async {
    fetchSessionsByScheduleCalls++;
    lastUserId = user.id;
    lastWeeklyScheduleId = weeklyScheduleId;
    return sessionsByScheduleResult;
  }

  @override
  Future<List<GroupSession>> fetchGroupSessionsInRange({
    required UserProfile user,
    required String groupId,
    required DateTime fromDate,
    required DateTime toDate,
  }) async {
    fetchGroupSessionsInRangeCalls++;
    lastUserId = user.id;
    lastGroupId = groupId;
    lastFromDate = fromDate;
    lastToDate = toDate;
    if (rangeError != null) {
      throw rangeError!;
    }
    return sessionsInRangeResult;
  }

  @override
  Future<WeeklySchedule> createWeeklySchedule({
    required UserProfile actor,
    required String groupId,
    required DateTime weekStartDate,
    String? copiedFromWeekId,
  }) =>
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
  }) =>
      throw UnimplementedError();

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
  }) =>
      throw UnimplementedError();

  @override
  Future<void> deleteSession({
    required UserProfile actor,
    required String sessionId,
  }) =>
      throw UnimplementedError();
}

UserProfile _testUser() => UserProfile(
      id: 'u-1',
      username: 'supervisor_1',
      fullName: 'مشرف تجريبي',
      role: UserRole.secondarySupervisor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Step 4.1.5 Schedules Providers', () {
    test('schedulesRepositoryProvider provides SupabaseSchedulesRepository',
        () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_testUser())),
          supabaseClientProvider.overrideWithValue(null),
          localDatabaseProvider.overrideWithValue(LocalDatabase.instance),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.notifier).restoreSession();
      final repo = container.read(schedulesRepositoryProvider);
      expect(repo, isA<SupabaseSchedulesRepository>());
    });

    test(
        'weeklyScheduleProvider returns null without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeSchedulesRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        weeklyScheduleProvider((
          groupId: 'g-1',
          weekStartDate: DateTime(2026, 12, 20),
        )).future,
      );

      expect(result, isNull);
      expect(fakeRepo.fetchWeeklyScheduleCalls, 0);
    });

    test(
        'weeklyScheduleProvider calls fetchWeeklySchedule and preserves isFromCache',
        () async {
      final cachedSchedule = WeeklySchedule(
        id: 'ws-1',
        groupId: 'g-1',
        weekStartDate: DateTime(2026, 12, 20),
        createdBy: 'u-1',
        createdAt: DateTime.utc(2026, 12, 18),
        isFromCache: true,
      );
      final fakeRepo = _FakeSchedulesRepo(weeklyScheduleResult: cachedSchedule);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final weekStart = DateTime(2026, 12, 20);
      final result = await container.read(
        weeklyScheduleProvider((
          groupId: 'g-1',
          weekStartDate: weekStart,
        )).future,
      );

      expect(fakeRepo.fetchWeeklyScheduleCalls, 1);
      expect(fakeRepo.lastUserId, 'u-1');
      expect(fakeRepo.lastGroupId, 'g-1');
      expect(fakeRepo.lastWeekStartDate, weekStart);
      expect(result?.id, 'ws-1');
      expect(result?.isFromCache, isTrue);
    });

    test(
        'scheduleSessionsProvider returns empty list without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeSchedulesRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(scheduleSessionsProvider('ws-1').future);

      expect(result, isEmpty);
      expect(fakeRepo.fetchSessionsByScheduleCalls, 0);
    });

    test(
        'scheduleSessionsProvider calls fetchSessionsBySchedule with scheduleId',
        () async {
      final session = GroupSession(
        id: 'sess-1',
        weeklyScheduleId: 'ws-1',
        groupId: 'g-1',
        sessionType: SessionType.memorization,
        allowedOps: const SessionAllowedOps(),
        sessionDate: DateTime(2026, 12, 21),
        startTime: '08:00:00',
        endTime: '10:00:00',
        isExceptional: false,
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final fakeRepo = _FakeSchedulesRepo(sessionsByScheduleResult: [session]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(scheduleSessionsProvider('ws-1').future);

      expect(fakeRepo.fetchSessionsByScheduleCalls, 1);
      expect(fakeRepo.lastWeeklyScheduleId, 'ws-1');
      expect(result, hasLength(1));
      expect(result.first.id, 'sess-1');
    });

    test(
        'groupSessionsInRangeProvider returns empty list without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeSchedulesRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        groupSessionsInRangeProvider((
          groupId: 'g-1',
          fromDate: DateTime(2026, 12, 20),
          toDate: DateTime(2026, 12, 26),
        )).future,
      );

      expect(result, isEmpty);
      expect(fakeRepo.fetchGroupSessionsInRangeCalls, 0);
    });

    test('groupSessionsInRangeProvider passes groupId and date range to repo',
        () async {
      final session = GroupSession(
        id: 'sess-2',
        groupId: 'g-1',
        sessionType: SessionType.activity,
        allowedOps: const SessionAllowedOps(memorization: false),
        sessionDate: DateTime(2026, 12, 22),
        startTime: '14:00:00',
        endTime: '15:30:00',
        isExceptional: true,
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final fakeRepo = _FakeSchedulesRepo(sessionsInRangeResult: [session]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final from = DateTime(2026, 12, 20);
      final to = DateTime(2026, 12, 26);
      final result = await container.read(
        groupSessionsInRangeProvider((
          groupId: 'g-1',
          fromDate: from,
          toDate: to,
        )).future,
      );

      expect(fakeRepo.fetchGroupSessionsInRangeCalls, 1);
      expect(fakeRepo.lastGroupId, 'g-1');
      expect(fakeRepo.lastFromDate, from);
      expect(fakeRepo.lastToDate, to);
      expect(result, hasLength(1));
      expect(result.first.id, 'sess-2');
    });

    test('groupSessionsInRangeProvider exposes repository errors as AsyncError',
        () async {
      final fakeRepo = _FakeSchedulesRepo(
        rangeError: const UnauthorizedScheduleActionException('غير مصرح'),
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          schedulesRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final query = (
        groupId: 'g-1',
        fromDate: DateTime(2026, 12, 20),
        toDate: DateTime(2026, 12, 26),
      );

      await expectLater(
        container.read(groupSessionsInRangeProvider(query).future),
        throwsA(isA<UnauthorizedScheduleActionException>()),
      );

      final asyncState = container.read(groupSessionsInRangeProvider(query));
      expect(asyncState, isA<AsyncError<List<GroupSession>>>());
    });
  });
}
