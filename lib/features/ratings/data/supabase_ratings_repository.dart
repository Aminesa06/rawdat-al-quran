import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/scoped_local_database.dart';
import '../../auth/domain/user_profile.dart';
import '../domain/ratings_repository.dart';
import '../domain/student_rating.dart';

class InvalidRatingDataException implements Exception {
  const InvalidRatingDataException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UnauthorizedRatingActionException implements Exception {
  const UnauthorizedRatingActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseRatingsRepository implements RatingsRepository {
  SupabaseRatingsRepository({
    required SupabaseClient? supabase,
    required ScopedLocalDatabase localDatabase,
  })  : _supabase = supabase,
        _localDatabase = localDatabase;

  final SupabaseClient? _supabase;
  final ScopedLocalDatabase _localDatabase;

  @override
  Future<List<StudentRating>> fetchRatingsForSession({
    required UserProfile user,
    required String sessionId,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedByWhere('session_id = ?', [sessionId]);
    }

    try {
      final rows = await client
          .from('student_ratings')
          .select()
          .eq('session_id', sessionId)
          .order('recorded_at_device', ascending: false);

      final ratings = (rows as List<dynamic>)
          .map((e) => StudentRating.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheRatings(
          'session_id = ? AND sync_status = ?', [sessionId, 'synced'], ratings);
      return ratings;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedByWhere('session_id = ?', [sessionId]);
    }
  }

  @override
  Future<List<StudentRating>> fetchRatingsForStudent({
    required UserProfile user,
    required String studentId,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedByWhere('student_id = ?', [studentId]);
    }

    try {
      final rows = await client
          .from('student_ratings')
          .select()
          .eq('student_id', studentId)
          .order('recorded_at_device', ascending: false);

      final ratings = (rows as List<dynamic>)
          .map((e) => StudentRating.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheRatings(
          'student_id = ? AND sync_status = ?', [studentId, 'synced'], ratings);
      return ratings;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedByWhere('student_id = ?', [studentId]);
    }
  }

  @override
  Future<StudentRating> saveRating({
    required UserProfile actor,
    required StudentRating rating,
  }) async {
    throw const InvalidRatingDataException(
      'لا يمكن إنشاء تقييم منفردًا؛ يجب إنشاؤه مع سجل الحفظ.',
    );
  }

  @override
  Future<StudentRating> updateRating({
    required UserProfile actor,
    required StudentRating rating,
  }) async {
    throw const InvalidRatingDataException(
      'لا يمكن تعديل التقييم منفردًا؛ يجب تعديله مع سجل الحفظ.',
    );
  }

  Future<void> _cacheRatings(
    String deleteWhere,
    List<Object?> deleteArgs,
    List<StudentRating> ratings,
  ) async {
    final db = _localDatabase;
    final batch = db.batch();
    batch.delete(
      'local_ratings',
      where: deleteWhere,
      whereArgs: deleteArgs,
    );
    for (final rating in ratings) {
      batch.insert(
        'local_ratings',
        rating.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<StudentRating>> _readCachedByWhere(
    String where,
    List<Object?> whereArgs,
  ) async {
    final db = _localDatabase;
    final rows = await db.query(
      'local_ratings',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'recorded_at_device DESC',
    );
    return rows.map(StudentRating.fromSqliteMap).toList(growable: false);
  }
}
