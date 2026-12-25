import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database_provider.dart';
import 'package:rawdat_al_quran/core/network/supabase_provider.dart';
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
    this.records = const [],
    this.error,
  });

  final List<AttendanceRecord> records;
  final Object? error;

  int fetchCalls = 0;
  String? lastUserId;
  String? lastSessionId;

  @override
  Future<List<AttendanceRecord>> fetchAttendanceForSession({
    required UserProfile user,
    required String sessionId,
  }) async {
    fetchCalls++;
    lastUserId = user.id;
    lastSessionId = sessionId;
    if (error != null) {
      throw error!;
    }
    return records;
  }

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
  }) async =>
      const {};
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

  group('Step 4.2.4 Attendance Providers', () {
    test('attendanceRepositoryProvider provides SupabaseAttendanceRepository',
        () {
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          scopedLocalDatabaseProvider.overrideWithValue(
            ScopedLocalDatabase(LocalDatabase.instance, 'test-user'),
          ),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(attendanceRepositoryProvider);
      expect(repo, isA<SupabaseAttendanceRepository>());
    });

    test(
        'sessionAttendanceProvider returns empty list without calling repo when unauthenticated',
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
          await container.read(sessionAttendanceProvider('sess-1').future);

      expect(result, isEmpty);
      expect(fakeRepo.fetchCalls, 0);
    });

    test(
        'sessionAttendanceProvider calls fetchAttendanceForSession with user and sessionId',
        () async {
      final record = AttendanceRecord(
        id: 'att-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        status: AttendanceStatus.present,
        source: AttendanceSource.manual,
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 8, 5),
      );
      final fakeRepo = _FakeAttendanceRepo(records: [record]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          attendanceRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(sessionAttendanceProvider('sess-1').future);

      expect(fakeRepo.fetchCalls, 1);
      expect(fakeRepo.lastUserId, 'u-1');
      expect(fakeRepo.lastSessionId, 'sess-1');
      expect(result, hasLength(1));
      expect(result.first.id, 'att-1');
    });

    test('sessionAttendanceProvider exposes repository errors as AsyncError',
        () async {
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
        container.read(sessionAttendanceProvider('sess-1').future),
        throwsA(isA<UnauthorizedAttendanceActionException>()),
      );

      final state = container.read(sessionAttendanceProvider('sess-1'));
      expect(state, isA<AsyncError<List<AttendanceRecord>>>());
    });
  });
}
