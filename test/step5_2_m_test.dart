import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/network/supabase_provider.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/ratings/application/ratings_providers.dart';
import 'package:rawdat_al_quran/features/ratings/data/supabase_ratings_repository.dart';
import 'package:rawdat_al_quran/features/ratings/domain/ratings_repository.dart';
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

class _FakeRatingsRepo implements RatingsRepository {
  _FakeRatingsRepo({
    this.sessionRatings = const [],
    this.studentRatings = const [],
    this.error,
  });

  final List<StudentRating> sessionRatings;
  final List<StudentRating> studentRatings;
  final Object? error;

  int sessionCalls = 0;
  int studentCalls = 0;
  String? lastSessionId;
  String? lastStudentId;

  @override
  Future<List<StudentRating>> fetchRatingsForSession({
    required UserProfile user,
    required String sessionId,
  }) async {
    sessionCalls++;
    lastSessionId = sessionId;
    if (error != null) throw error!;
    return sessionRatings;
  }

  @override
  Future<List<StudentRating>> fetchRatingsForStudent({
    required UserProfile user,
    required String studentId,
  }) async {
    studentCalls++;
    lastStudentId = studentId;
    if (error != null) throw error!;
    return studentRatings;
  }

  @override
  Future<StudentRating> saveRating({
    required UserProfile actor,
    required StudentRating rating,
  }) =>
      throw UnimplementedError();

  @override
  Future<StudentRating> updateRating({
    required UserProfile actor,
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

  final sample = StudentRating(
    id: 'rat-1',
    sessionId: 'sess-1',
    studentId: 'stu-1',
    stars: 5,
    comment: 'ممتاز',
    ratedBy: 'u-1',
    recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
  );

  group('Step 5.2-M Ratings Providers', () {
    test('ratingsRepositoryProvider provides SupabaseRatingsRepository', () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          supabaseClientProvider.overrideWithValue(null),
          localDatabaseProvider.overrideWithValue(LocalDatabase.instance),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      expect(
        container.read(ratingsRepositoryProvider),
        isA<SupabaseRatingsRepository>(),
      );
    });

    test(
        'sessionRatingsProvider returns empty list without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeRatingsRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          ratingsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(sessionRatingsProvider('sess-1').future);

      expect(result, isEmpty);
      expect(fakeRepo.sessionCalls, 0);
    });

    test(
        'sessionRatingsProvider fetches ratings for session when authenticated',
        () async {
      final fakeRepo = _FakeRatingsRepo(sessionRatings: [sample]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          ratingsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(sessionRatingsProvider('sess-1').future);

      expect(fakeRepo.sessionCalls, 1);
      expect(fakeRepo.lastSessionId, 'sess-1');
      expect(result, hasLength(1));
      expect(result.first.stars, 5);
    });

    test(
        'studentRatingsProvider fetches ratings for student and exposes errors as AsyncError',
        () async {
      final fakeRepo = _FakeRatingsRepo(studentRatings: [sample]);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          ratingsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result =
          await container.read(studentRatingsProvider('stu-1').future);
      expect(fakeRepo.studentCalls, 1);
      expect(fakeRepo.lastStudentId, 'stu-1');
      expect(result, hasLength(1));

      final errorRepo = _FakeRatingsRepo(
        error: const UnauthorizedRatingActionException('غير مصرح'),
      );
      final errorContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          ratingsRepositoryProvider.overrideWithValue(errorRepo),
        ],
      );
      addTearDown(errorContainer.dispose);
      await errorContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await expectLater(
        errorContainer.read(studentRatingsProvider('stu-1').future),
        throwsA(isA<UnauthorizedRatingActionException>()),
      );
      expect(
        errorContainer.read(studentRatingsProvider('stu-1')),
        isA<AsyncError<List<StudentRating>>>(),
      );
    });
  });
}
