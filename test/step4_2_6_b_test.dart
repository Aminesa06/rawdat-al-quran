import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/attendance/application/attendance_providers.dart';
import 'package:rawdat_al_quran/features/attendance/data/supabase_attendance_repository.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_record.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_repository.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

class _FakeAttendanceRepo implements AttendanceRepository {
  _FakeAttendanceRepo({
    this.absencesResult = const {},
    this.error,
  });

  final Map<String, int> absencesResult;
  final Object? error;

  int calls = 0;
  String? lastGroupId;
  String? lastCurrentSessionId;
  DateTime? lastBeforeSessionDate;
  String? lastBeforeStartTime;

  @override
  Future<List<AttendanceRecord>> fetchAttendanceForSession({
    required UserProfile user,
    required String sessionId,
  }) async =>
      const [];

  @override
  Future<AttendanceRecord> saveAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  }) =>
      throw UnimplementedError();

  @override
  Future<AttendanceRecord> updateAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  }) =>
      throw UnimplementedError();

  @override
  Future<Map<String, int>> fetchConsecutiveAbsencesForGroup({
    required UserProfile user,
    required String groupId,
    required String currentSessionId,
    required DateTime beforeSessionDate,
    required String beforeStartTime,
  }) async {
    calls++;
    lastGroupId = groupId;
    lastCurrentSessionId = currentSessionId;
    lastBeforeSessionDate = beforeSessionDate;
    lastBeforeStartTime = beforeStartTime;
    if (error != null) {
      throw error!;
    }
    return absencesResult;
  }
}

UserProfile _testUser() => UserProfile(
      id: 'u-1',
      username: 'instructor_1',
      fullName: 'مؤطر تجريبي',
      role: UserRole.instructor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final query = (
    groupId: 'g-1',
    currentSessionId: 'sess-current',
    beforeSessionDate: DateTime(2026, 12, 18),
    beforeStartTime: '10:00:00',
  );

  group('Step 4.2.6-B Consecutive Absences Provider', () {
    test('returns empty map without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeAttendanceRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          attendanceRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(consecutiveAbsencesProvider(query).future);

      expect(result, isEmpty);
      expect(fakeRepo.calls, 0);
    });

    test(
        'calls fetchConsecutiveAbsencesForGroup with exact params and returns map',
        () async {
      final fakeRepo = _FakeAttendanceRepo(
        absencesResult: {'stu-1': 3, 'stu-2': 1},
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          attendanceRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(consecutiveAbsencesProvider(query).future);

      expect(fakeRepo.calls, 1);
      expect(fakeRepo.lastGroupId, 'g-1');
      expect(fakeRepo.lastCurrentSessionId, 'sess-current');
      expect(fakeRepo.lastBeforeSessionDate, DateTime(2026, 12, 18));
      expect(fakeRepo.lastBeforeStartTime, '10:00:00');
      expect(result, {'stu-1': 3, 'stu-2': 1});
    });

    test('exposes repository errors as AsyncError', () async {
      final fakeRepo = _FakeAttendanceRepo(
        error: const UnauthorizedAttendanceActionException('غير مصرح'),
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          attendanceRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await expectLater(
        container.read(consecutiveAbsencesProvider(query).future),
        throwsA(isA<UnauthorizedAttendanceActionException>()),
      );

      final state = container.read(consecutiveAbsencesProvider(query));
      expect(state, isA<AsyncError<Map<String, int>>>());
    });
  });
}
