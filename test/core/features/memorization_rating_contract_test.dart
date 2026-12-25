import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/memorization/data/supabase_memorization_repository.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_repository.dart';
import 'package:rawdat_al_quran/features/ratings/data/supabase_ratings_repository.dart';
import 'package:rawdat_al_quran/features/ratings/domain/student_rating.dart';

class _FakeLocalDatabase extends Fake implements LocalDatabase {
  @override
  Future<Database> get database => throw StateError('database must not open');
}

UserProfile _actor() => UserProfile(
      id: 'user-a',
      username: 'user-a',
      fullName: 'User A',
      role: UserRole.instructor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2025),
    );

MemorizationRecord _memorization() => MemorizationRecord(
      id: 'mem-1',
      sessionId: 'session-1',
      studentId: 'student-1',
      surahNumber: 114,
      ayahFrom: 1,
      ayahTo: 6,
      pageNumber: 604,
      recordedBy: 'user-a',
      recordedAtDevice: DateTime.utc(2025),
    );

StudentRating _rating() => StudentRating(
      id: 'rating-1',
      sessionId: 'session-1',
      studentId: 'student-1',
      stars: 5,
      ratedBy: 'user-a',
      recordedAtDevice: DateTime.utc(2025),
    );

void main() {
  final database = ScopedLocalDatabase(_FakeLocalDatabase(), 'user-a');
  final quran = QuranWarshService(assetLoader: () async => '{}');

  test('memorization cannot be created without its rating', () async {
    final repository = SupabaseMemorizationRepository(
      supabase: null,
      localDatabase: database,
      quranService: quran,
    );

    await expectLater(
      repository.saveMemorization(
        actor: _actor(),
        record: _memorization(),
      ),
      throwsA(isA<MemorizationRatingContractException>()),
    );
  });

  test('rating cannot be created independently', () async {
    final repository = SupabaseRatingsRepository(
      supabase: null,
      localDatabase: database,
    );

    await expectLater(
      repository.saveRating(
        actor: _actor(),
        rating: _rating(),
      ),
      throwsA(isA<InvalidRatingDataException>()),
    );
  });
}
