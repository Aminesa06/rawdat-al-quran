import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/scoped_local_database.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../../core/sync/domain/sync_identity.dart';
import '../../auth/domain/user_profile.dart';
import '../../ratings/domain/student_rating.dart';
import '../domain/memorization_record.dart';
import '../domain/memorization_repository.dart';
import 'quran_warsh_service.dart';

class InvalidMemorizationDataException implements Exception {
  const InvalidMemorizationDataException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UnauthorizedMemorizationActionException implements Exception {
  const UnauthorizedMemorizationActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseMemorizationRepository implements MemorizationRepository {
  SupabaseMemorizationRepository({
    required SupabaseClient? supabase,
    required ScopedLocalDatabase localDatabase,
    required QuranWarshService quranService,
    SyncIdentity? syncIdentity,
    DirectWriteGuard? directWriteGuard,
    Future<Map<String, dynamic>> Function(
            String fn, Map<String, dynamic> params)?
        rpcCaller,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _quranService = quranService,
        _syncIdentity = syncIdentity,
        _directWriteGuard = directWriteGuard,
        _rpcCaller = rpcCaller;

  final SupabaseClient? _supabase;
  final ScopedLocalDatabase _localDatabase;
  final QuranWarshService _quranService;
  final SyncIdentity? _syncIdentity;
  final DirectWriteGuard? _directWriteGuard;
  final Future<Map<String, dynamic>> Function(
      String fn, Map<String, dynamic> params)? _rpcCaller;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForSession({
    required UserProfile user,
    required String sessionId,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedByWhere('session_id = ?', [sessionId]);
    }

    try {
      final rows = await client
          .from('memorization_records')
          .select()
          .eq('session_id', sessionId)
          .order('created_at', ascending: false);

      final records = (rows as List<dynamic>)
          .map((e) => MemorizationRecord.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheRecords(
          'session_id = ? AND sync_status = ?', [sessionId, 'synced'], records);
      return records;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedByWhere('session_id = ?', [sessionId]);
    }
  }

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForStudent({
    required UserProfile user,
    required String studentId,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedByWhere('student_id = ?', [studentId]);
    }

    try {
      final rows = await client
          .from('memorization_records')
          .select()
          .eq('student_id', studentId)
          .order('created_at', ascending: false);

      final records = (rows as List<dynamic>)
          .map((e) => MemorizationRecord.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheRecords(
          'student_id = ? AND sync_status = ?', [studentId, 'synced'], records);
      return records;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedByWhere('student_id = ?', [studentId]);
    }
  }

  @override
  Future<MemorizationRecord> saveMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  }) async {
    throw const MemorizationRatingContractException(
      'لا يمكن إنشاء الحفظ دون التقييم المرتبط به.',
    );
  }

  @override
  Future<MemorizationRecord> updateMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  }) async {
    throw const MemorizationRatingContractException(
      'لا يمكن تعديل الحفظ منفردًا؛ يجب تعديل الحفظ والتقييم معًا.',
    );
  }

  Future<void> _validateRecord(MemorizationRecord record) async {
    if (record.ayahFrom < 1 || record.ayahTo < record.ayahFrom) {
      throw const InvalidMemorizationDataException(
        'نطاق الآيات غير صالح: يجب أن تكون آية النهاية أكبر من أو تساوي آية البداية.',
      );
    }

    final data = await _quranService.load();
    final surah = data.getSurahByNumber(record.surahNumber);
    if (surah == null) {
      throw const InvalidMemorizationDataException('رقم السورة غير صالح.');
    }
    if (record.ayahTo > surah.ayahCount) {
      throw InvalidMemorizationDataException(
        'رقم الآية يتجاوز عدد آيات سورة ${surah.nameAr} (${surah.ayahCount}).',
      );
    }
    if (record.pageNumber < 1 || record.pageNumber > data.totalPages) {
      throw const InvalidMemorizationDataException('رقم الصفحة غير صالح.');
    }
  }

  bool _canWriteRemotely(UserProfile actor) {
    final identity = _syncIdentity;
    return identity != null &&
        identity.canSyncRemotely &&
        identity.currentUserId == actor.id;
  }

  void _validateLocalActor(UserProfile actor) {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ العملية دون حارس كتابة موثوق.',
      );
    }
    guard.validateLocal(
      actorId: actor.id,
      operation: DirectWriteOperation.memorization,
    );
  }

  void _validateRemoteActor(UserProfile actor) {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ الكتابة البعيدة دون حارس كتابة موثوق.',
      );
    }
    guard.validateRemote(
      actorId: actor.id,
      operation: DirectWriteOperation.memorization,
    );
  }

  Future<void> _cacheRecords(
    String deleteWhere,
    List<Object?> deleteArgs,
    List<MemorizationRecord> records,
  ) async {
    final db = _localDatabase;
    final batch = db.batch();
    batch.delete(
      'local_memorization',
      where: deleteWhere,
      whereArgs: deleteArgs,
    );
    for (final record in records) {
      batch.insert(
        'local_memorization',
        record.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<MemorizationRecord>> _readCachedByWhere(
    String where,
    List<Object?> whereArgs,
  ) async {
    final db = _localDatabase;
    final rows = await db.query(
      'local_memorization',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'recorded_at_device DESC',
    );
    return rows.map(MemorizationRecord.fromSqliteMap).toList(growable: false);
  }

  @override
  Future<MemorizationWithRatingResult> saveMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) async {
    _validateLocalActor(actor);
    await _validateRecord(memorization);
    if (rating.stars < 1 || rating.stars > 5) {
      throw const InvalidMemorizationDataException(
        'يجب أن يكون التقييم بين 1 و5 نجوم.',
      );
    }

    final pendingMem = MemorizationRecord(
      id: memorization.id,
      sessionId: memorization.sessionId,
      studentId: memorization.studentId,
      surahNumber: memorization.surahNumber,
      ayahFrom: memorization.ayahFrom,
      ayahTo: memorization.ayahTo,
      pageNumber: memorization.pageNumber,
      recordedBy: memorization.recordedBy,
      recordedAtDevice: memorization.recordedAtDevice,
      isLateEntry: memorization.isLateEntry,
      syncStatus: 'pending',
      isFromCache: true,
    );

    final pendingRat = StudentRating(
      id: rating.id,
      sessionId: rating.sessionId,
      studentId: rating.studentId,
      stars: rating.stars,
      comment: rating.comment,
      ratedBy: rating.ratedBy,
      recordedAtDevice: rating.recordedAtDevice,
      isLateEntry: rating.isLateEntry,
      syncStatus: 'pending',
      isFromCache: true,
    );

    final memOpId = 'mem_insert_${memorization.id}';
    final ratOpId = 'rat_insert_${rating.id}';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final db = _localDatabase;
    await db.transaction((txn) async {
      await txn.insert(
        'local_memorization',
        pendingMem.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'local_ratings',
        pendingRat.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insertSyncQueueOperation(
        {
          'operation_id': memOpId,
          'entity_type': 'memorization',
          'entity_id': memorization.id,
          'operation_type': 'insert',
          'payload': jsonEncode(pendingMem.toJson()),
          'recorded_at_device': pendingMem.recordedAtDevice.toIso8601String(),
          'status': 'pending',
          'retry_count': 0,
          'last_error': null,
          'created_at': nowIso,
          'session_user_id': actor.id,
          // مهلة للإرسال المباشر حتى لا يرسلها الطابور في نفس اللحظة.
          if (_canWriteRemotely(actor))
            'next_retry_at': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insertSyncQueueOperation(
        {
          'operation_id': ratOpId,
          'entity_type': 'rating',
          'entity_id': rating.id,
          'operation_type': 'insert',
          'payload': jsonEncode(pendingRat.toJson()),
          'recorded_at_device': pendingRat.recordedAtDevice.toIso8601String(),
          'status': 'pending',
          'retry_count': 0,
          'last_error': null,
          'created_at': nowIso,
          'session_user_id': actor.id,
          // مهلة للإرسال المباشر حتى لا يرسلها الطابور في نفس اللحظة.
          if (_canWriteRemotely(actor))
            'next_retry_at': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });

    final client = _supabase;
    final rpcCaller = _rpcCaller;
    if (!_canWriteRemotely(actor) || (client == null && rpcCaller == null)) {
      return MemorizationWithRatingResult(
        memorization: pendingMem,
        rating: pendingRat,
      );
    }

    _validateRemoteActor(actor);

    try {
      final params = <String, dynamic>{
        'p_memorization_id': pendingMem.id,
        'p_rating_id': pendingRat.id,
        'p_session_id': pendingMem.sessionId,
        'p_student_id': pendingMem.studentId,
        'p_surah_number': pendingMem.surahNumber,
        'p_ayah_from': pendingMem.ayahFrom,
        'p_ayah_to': pendingMem.ayahTo,
        'p_page_number': pendingMem.pageNumber,
        'p_stars': pendingRat.stars,
        'p_comment': pendingRat.comment,
        'p_recorded_at_device': pendingMem.recordedAtDevice.toIso8601String(),
        'p_is_late_entry': pendingMem.isLateEntry,
      };
      final response = rpcCaller != null
          ? await rpcCaller('save_memorization_with_rating', params)
          : await client!.rpc('save_memorization_with_rating', params: params);

      final map = response as Map<String, dynamic>;
      final syncedMem = MemorizationRecord.fromJson(
        map['memorization'] as Map<String, dynamic>,
      );
      final syncedRat = StudentRating.fromJson(
        map['rating'] as Map<String, dynamic>,
      );

      await db.transaction((txn) async {
        await txn.insert(
          'local_memorization',
          syncedMem.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.insert(
          'local_ratings',
          syncedRat.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.acknowledgeSyncQueueOperation(memOpId);
        await txn.acknowledgeSyncQueueOperation(ratOpId);
      });

      return MemorizationWithRatingResult(
        memorization: syncedMem,
        rating: syncedRat,
      );
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedMemorizationActionException(
          'ليس لديك صلاحية تسجيل الحفظ والتقييم لهذه الحصة.',
        );
      }
      if (e.code == '23514') {
        throw const InvalidMemorizationDataException(
          'بيانات الحفظ أو التقييم غير صالحة.',
        );
      }
      rethrow;
    } catch (_) {
      return MemorizationWithRatingResult(
        memorization: pendingMem,
        rating: pendingRat,
      );
    }
  }

  @override
  Future<MemorizationWithRatingResult> updateMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) async {
    await _validateRecord(memorization);
    if (rating.stars < 1 || rating.stars > 5) {
      throw const InvalidMemorizationDataException(
        'يجب أن يكون التقييم بين 1 و5 نجوم.',
      );
    }
    _validateLocalActor(actor);

    final pendingMem = MemorizationRecord(
      id: memorization.id,
      sessionId: memorization.sessionId,
      studentId: memorization.studentId,
      surahNumber: memorization.surahNumber,
      ayahFrom: memorization.ayahFrom,
      ayahTo: memorization.ayahTo,
      pageNumber: memorization.pageNumber,
      recordedBy: memorization.recordedBy,
      recordedAtDevice: memorization.recordedAtDevice,
      isLateEntry: memorization.isLateEntry,
      syncStatus: 'pending',
      isFromCache: true,
    );
    final pendingRat = StudentRating(
      id: rating.id,
      sessionId: rating.sessionId,
      studentId: rating.studentId,
      stars: rating.stars,
      comment: rating.comment,
      ratedBy: rating.ratedBy,
      recordedAtDevice: rating.recordedAtDevice,
      isLateEntry: rating.isLateEntry,
      syncStatus: 'pending',
      isFromCache: true,
    );

    final memOpId = 'mem_update_${memorization.id}';
    final ratOpId = 'rat_update_${rating.id}';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _localDatabase.transaction((txn) async {
      final memChanged = await txn.update(
        'local_memorization',
        pendingMem.toSqliteMap(),
        where: 'id = ?',
        whereArgs: [pendingMem.id],
      );
      final ratingChanged = await txn.update(
        'local_ratings',
        pendingRat.toSqliteMap(),
        where: 'id = ?',
        whereArgs: [pendingRat.id],
      );
      if (memChanged != 1 || ratingChanged != 1) {
        throw const MemorizationRatingContractException(
          'لا يمكن تعديل الحفظ والتقييم دون وجود السجلين المرتبطين.',
        );
      }
      await txn.insertSyncQueueOperation(
        {
          'operation_id': memOpId,
          'entity_type': 'memorization',
          'entity_id': memorization.id,
          'operation_type': 'update',
          'payload': jsonEncode(pendingMem.toJson()),
          'recorded_at_device': pendingMem.recordedAtDevice.toIso8601String(),
          'status': 'pending',
          'retry_count': 0,
          'last_error': null,
          'created_at': nowIso,
          'session_user_id': actor.id,
          // مهلة للإرسال المباشر حتى لا يرسلها الطابور في نفس اللحظة.
          if (_canWriteRemotely(actor))
            'next_retry_at': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insertSyncQueueOperation(
        {
          'operation_id': ratOpId,
          'entity_type': 'rating',
          'entity_id': rating.id,
          'operation_type': 'update',
          'payload': jsonEncode(pendingRat.toJson()),
          'recorded_at_device': pendingRat.recordedAtDevice.toIso8601String(),
          'status': 'pending',
          'retry_count': 0,
          'last_error': null,
          'created_at': nowIso,
          'session_user_id': actor.id,
          // مهلة للإرسال المباشر حتى لا يرسلها الطابور في نفس اللحظة.
          if (_canWriteRemotely(actor))
            'next_retry_at': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });

    final client = _supabase;
    final rpcCaller = _rpcCaller;
    if (!_canWriteRemotely(actor) || (client == null && rpcCaller == null)) {
      return MemorizationWithRatingResult(
        memorization: pendingMem,
        rating: pendingRat,
      );
    }
    _validateRemoteActor(actor);

    try {
      final params = <String, dynamic>{
        'p_memorization_id': pendingMem.id,
        'p_rating_id': pendingRat.id,
        'p_session_id': pendingMem.sessionId,
        'p_student_id': pendingMem.studentId,
        'p_surah_number': pendingMem.surahNumber,
        'p_ayah_from': pendingMem.ayahFrom,
        'p_ayah_to': pendingMem.ayahTo,
        'p_page_number': pendingMem.pageNumber,
        'p_stars': pendingRat.stars,
        'p_comment': pendingRat.comment,
        'p_recorded_at_device': pendingMem.recordedAtDevice.toIso8601String(),
        'p_is_late_entry': pendingMem.isLateEntry,
      };
      final response = rpcCaller != null
          ? await rpcCaller('save_memorization_with_rating', params)
          : await client!.rpc('save_memorization_with_rating', params: params);
      final map = response as Map<String, dynamic>;
      final syncedMem = MemorizationRecord.fromJson(
        map['memorization'] as Map<String, dynamic>,
      );
      final syncedRat = StudentRating.fromJson(
        map['rating'] as Map<String, dynamic>,
      );
      await _localDatabase.transaction((txn) async {
        await txn.insert(
          'local_memorization',
          syncedMem.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.insert(
          'local_ratings',
          syncedRat.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.acknowledgeSyncQueueOperation(memOpId);
        await txn.acknowledgeSyncQueueOperation(ratOpId);
      });
      return MemorizationWithRatingResult(
        memorization: syncedMem,
        rating: syncedRat,
      );
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedMemorizationActionException(
          'ليس لديك صلاحية تعديل الحفظ والتقييم لهذه الحصة.',
        );
      }
      rethrow;
    } catch (_) {
      return MemorizationWithRatingResult(
        memorization: pendingMem,
        rating: pendingRat,
      );
    }
  }
}
