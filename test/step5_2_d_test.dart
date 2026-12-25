import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database_provider.dart';
import 'package:rawdat_al_quran/core/network/supabase_provider.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/memorization/application/memorization_providers.dart';
import 'package:rawdat_al_quran/features/memorization/data/supabase_memorization_repository.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_repository.dart';
import 'package:rawdat_al_quran/features/ratings/domain/student_rating.dart';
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

class _FakeMemorizationRepo implements MemorizationRepository {
  _FakeMemorizationRepo({
    this.sessionRecords = const [],
    this.studentRecords = const [],
    this.error,
  });

  final List<MemorizationRecord> sessionRecords;
  final List<MemorizationRecord> studentRecords;
  final Object? error;

  int sessionCalls = 0;
  int studentCalls = 0;
  String? lastSessionId;
  String? lastStudentId;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForSession({
    required UserProfile user,
    required String sessionId,
  }) async {
    sessionCalls++;
    lastSessionId = sessionId;
    if (error != null) throw error!;
    return sessionRecords;
  }

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForStudent({
    required UserProfile user,
    required String studentId,
  }) async {
    studentCalls++;
    lastStudentId = studentId;
    if (error != null) throw error!;
    return studentRecords;
  }

  @override
  Future<MemorizationRecord> saveMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  }) =>
      throw UnimplementedError();

  @override
  Future<MemorizationRecord> updateMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  }) =>
      throw UnimplementedError();

  @override
  Future<MemorizationWithRatingResult> updateMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) =>
      throw UnimplementedError();

  @override
  Future<MemorizationWithRatingResult> saveMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) =>
      throw UnimplementedError();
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

  final sample = MemorizationRecord(
    id: 'mem-1',
    sessionId: 'sess-1',
    studentId: 'stu-1',
    surahNumber: 114,
    ayahFrom: 1,
    ayahTo: 6,
    pageNumber: 604,
    recordedBy: 'u-1',
    recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
  );

  group('Step 5.2-D Memorization Providers', () {
    test(
        'memorizationRepositoryProvider provides SupabaseMemorizationRepository',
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

      expect(
        container.read(memorizationRepositoryProvider),
        isA<SupabaseMemorizationRepository>(),
      );
    });

    test(
        'sessionMemorizationProvider returns empty list without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeMemorizationRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          memorizationRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(sessionMemorizationProvider('sess-1').future);

      expect(result, isEmpty);
      expect(fakeRepo.sessionCalls, 0);
    });

    test(
        'sessionMemorizationProvider fetches records for session when authenticated',
        () async {
      final fakeRepo = _FakeMemorizationRepo(sessionRecords: [sample]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          memorizationRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(sessionMemorizationProvider('sess-1').future);

      expect(fakeRepo.sessionCalls, 1);
      expect(fakeRepo.lastSessionId, 'sess-1');
      expect(result, hasLength(1));
      expect(result.first.id, 'mem-1');
    });

    test(
        'studentMemorizationProvider fetches records for student and exposes errors as AsyncError',
        () async {
      final fakeRepo = _FakeMemorizationRepo(studentRecords: [sample]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          memorizationRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(studentMemorizationProvider('stu-1').future);
      expect(fakeRepo.studentCalls, 1);
      expect(fakeRepo.lastStudentId, 'stu-1');
      expect(result, hasLength(1));

      final errorRepo = _FakeMemorizationRepo(
        error: const UnauthorizedMemorizationActionException('غير مصرح'),
      );
      final errorContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          memorizationRepositoryProvider.overrideWithValue(errorRepo),
        ],
      );
      addTearDown(errorContainer.dispose);
      await errorContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await expectLater(
        errorContainer.read(studentMemorizationProvider('stu-1').future),
        throwsA(isA<UnauthorizedMemorizationActionException>()),
      );
      expect(
        errorContainer.read(studentMemorizationProvider('stu-1')),
        isA<AsyncError<List<MemorizationRecord>>>(),
      );
    });
  });
}
