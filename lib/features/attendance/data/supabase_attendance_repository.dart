import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/scoped_local_database.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../../core/sync/domain/sync_identity.dart';
import '../../auth/domain/user_profile.dart';
import '../domain/attendance_record.dart';
import '../domain/attendance_repository.dart';

class UnauthorizedAttendanceActionException implements Exception {
  const UnauthorizedAttendanceActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class InvalidQrAttendanceResponseException implements Exception {
  const InvalidQrAttendanceResponseException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseAttendanceRepository implements AttendanceRepository {
  SupabaseAttendanceRepository({
    required SupabaseClient? supabase,
    required ScopedLocalDatabase localDatabase,
    SyncIdentity? syncIdentity,
    DirectWriteGuard? directWriteGuard,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _syncIdentity = syncIdentity,
        _directWriteGuard = directWriteGuard;

  final SupabaseClient? _supabase;
  final ScopedLocalDatabase _localDatabase;
  final SyncIdentity? _syncIdentity;
  final DirectWriteGuard? _directWriteGuard;

  @override
  Future<List<AttendanceRecord>> fetchAttendanceForSession({
    required UserProfile user,
    required String sessionId,
  }) async {
    final client = _supabase;
    if (client == null) {
      return await _readCachedAttendance(sessionId);
    }

    try {
      final rows = await client
          .from('attendance')
          .select()
          .eq('session_id', sessionId)
          .timeout(const Duration(seconds: 8));

      final records = (rows as List<dynamic>)
          .map((e) => AttendanceRecord.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheAttendance(sessionId, records);
      return await _readCachedAttendance(sessionId);
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedAttendance(sessionId);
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
      operation: DirectWriteOperation.attendance,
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
      operation: DirectWriteOperation.attendance,
    );
  }

  /// Issues a one-time replacement token. The database RPC performs the
  /// student/group authorization and stores only a digest of the token.
  Future<String> issueStudentQrToken({
    required UserProfile actor,
    required String studentId,
  }) async {
    _validateRemoteActor(actor);
    final client = _supabase;
    if (client == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.offlineOnlyOperation,
        'يتطلب إصدار رمز QR اتصالاً بالإنترنت.',
      );
    }
    final result = await client.rpc(
      'issue_student_qr_token',
      params: {'p_student_id': studentId},
    );
    return result as String;
  }

  /// Records QR attendance atomically and returns whether a new row was made.
  Future<({String attendanceId, bool created, String studentId})>
      recordQrAttendance({
    required UserProfile actor,
    required String token,
    required String sessionId,
  }) async {
    _validateRemoteActor(actor);
    final client = _supabase;
    if (client == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.offlineOnlyOperation,
        'يتطلب تسجيل الحضور عبر QR اتصالاً بالإنترنت.',
      );
    }
    final result = await client.rpc(
      'record_qr_attendance',
      params: {
        'p_qr_token': token,
        'p_session_id': sessionId,
      },
    );
    if (result is! List || result.length != 1) {
      throw const InvalidQrAttendanceResponseException(
        'استجابة تسجيل الحضور غير صالحة: يجب أن تحتوي على صف واحد فقط.',
      );
    }

    final rawRow = result.first;
    if (rawRow is! Map) {
      throw const InvalidQrAttendanceResponseException(
        'استجابة تسجيل الحضور غير صالحة: الصف ليس كائنًا.',
      );
    }
    final row = Map<String, dynamic>.from(rawRow);
    final attendanceId = row['attendance_id'];
    final created = row['created'];
    final studentId = row['student_id'];
    if (attendanceId is! String ||
        attendanceId.isEmpty ||
        created is! bool ||
        studentId is! String ||
        studentId.isEmpty) {
      throw const InvalidQrAttendanceResponseException(
        'استجابة تسجيل الحضور غير صالحة: الحقول المطلوبة ناقصة أو بأنواع غير صحيحة.',
      );
    }

    return (
      attendanceId: attendanceId,
      created: created,
      studentId: studentId,
    );
  }

  @override
  Future<AttendanceRecord> saveAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  }) async {
    return _persistAndSync(
      actor: actor,
      record: record,
      operationType: 'insert',
    );
  }

  @override
  Future<AttendanceRecord> updateAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  }) async {
    return _persistAndSync(
      actor: actor,
      record: record,
      operationType: 'update',
    );
  }

  Future<AttendanceRecord> _persistAndSync({
    required UserProfile actor,
    required AttendanceRecord record,
    required String operationType,
  }) async {
    _validateLocalActor(actor);
    final pendingRecord = AttendanceRecord(
      id: record.id,
      sessionId: record.sessionId,
      studentId: record.studentId,
      status: record.status,
      source: record.source,
      absenceNote: record.absenceNote,
      recordedBy: record.recordedBy,
      recordedAtDevice: record.recordedAtDevice,
      syncedAtServer: record.syncedAtServer,
      isLateEntry: record.isLateEntry,
      updatedBy: operationType == 'update' ? actor.id : record.updatedBy,
      updatedAt: record.updatedAt,
      syncStatus: 'pending',
      isFromCache: true,
    );

    final operationId = 'att_${operationType}_${record.id}';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final db = _localDatabase;
    await db.transaction((txn) async {
      // تنظيف السجلات القديمة ذات المعرف غير الصالح (ليس UUID).
      await txn.purgeInvalidAttendanceRecords();
      await txn.insert(
        'local_attendance',
        pendingRecord.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insertSyncQueueOperation(
        {
          'operation_id': operationId,
          'entity_type': 'attendance',
          'entity_id': record.id,
          'operation_type': operationType,
          'payload': jsonEncode(pendingRecord.toJson()),
          'recorded_at_device':
              pendingRecord.recordedAtDevice.toIso8601String(),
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
    if (client == null || !_canWriteRemotely(actor)) {
      return pendingRecord;
    }

    _validateRemoteActor(actor);

    try {
      final Map<String, dynamic> row;
      if (operationType == 'insert') {
        row = await client
            .from('attendance')
            .insert(pendingRecord.toJson())
            .select()
            .single();
      } else {
        row = await client
            .from('attendance')
            .update({
              'status': pendingRecord.status.dbValue,
              'source': pendingRecord.source.dbValue,
              'absence_note': pendingRecord.absenceNote,
              'is_late_entry': pendingRecord.isLateEntry,
              'updated_by': actor.id,
            })
            .eq('id', pendingRecord.id)
            .select()
            .single();
      }

      final syncedRecord = AttendanceRecord.fromJson(row);
      await db.transaction((txn) async {
        await txn.insert(
          'local_attendance',
          syncedRecord.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.acknowledgeSyncQueueOperation(operationId);
      });
      return syncedRecord;
    } on PostgrestException catch (e) {
      // الخادم رفض العملية: لا نتركها معلقة حتى لا تبقى الشارة "انتظار".
      await db.transaction((txn) async {
        await txn.delete(
          'local_attendance',
          where: 'id = ?',
          whereArgs: [pendingRecord.id],
        );
        await txn.acknowledgeSyncQueueOperation(operationId);
      });
      if (e.code == '42501') {
        throw const UnauthorizedAttendanceActionException(
          'ليس لديك صلاحية تسجيل أو تعديل الحضور لهذه الحصة.',
        );
      }
      rethrow;
    } catch (_) {
      return pendingRecord;
    }
  }

  Future<void> _cacheAttendance(
    String sessionId,
    List<AttendanceRecord> records,
  ) async {
    final db = _localDatabase;
    final pendingRows = await db.query(
      'local_attendance',
      where: 'session_id = ? AND sync_status = ?',
      whereArgs: [sessionId, 'pending'],
    );
    final pending = pendingRows.map((r) => r['student_id']).toSet();

    final batch = db.batch();
    batch.delete(
      'local_attendance',
      where: 'session_id = ? AND sync_status = ?',
      whereArgs: [sessionId, 'synced'],
    );
    for (final record in records) {
      if (pending.contains(record.studentId)) continue;
      batch.insert(
        'local_attendance',
        record.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<AttendanceRecord>> _readCachedAttendance(String sessionId) async {
    final db = _localDatabase;
    final rows = await db.query(
      'local_attendance',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    return rows.map(AttendanceRecord.fromSqliteMap).toList(growable: false);
  }

  @override
  Future<Map<String, int>> fetchConsecutiveAbsencesForGroup({
    required UserProfile user,
    required String groupId,
    required String currentSessionId,
    required DateTime beforeSessionDate,
    required String beforeStartTime,
  }) async {
    final beforeDateStr = beforeSessionDate.toIso8601String().split('T').first;
    final client = _supabase;
    if (client == null) {
      return _readConsecutiveAbsencesFromSqlite(
        groupId: groupId,
        currentSessionId: currentSessionId,
        beforeDateStr: beforeDateStr,
        beforeStartTime: beforeStartTime,
      );
    }

    try {
      final rows = await client
          .from('attendance')
          .select(
            'student_id, status, session_id, sessions!inner(id, group_id, session_date, start_time, allowed_ops)',
          )
          .eq('sessions.group_id', groupId)
          .lte('sessions.session_date', beforeDateStr);

      final normalized = (rows as List<dynamic>).map((raw) {
        final map = raw as Map<String, dynamic>;
        final session = map['sessions'] as Map<String, dynamic>;
        return <String, dynamic>{
          'student_id': map['student_id'],
          'status': map['status'],
          'session_id': map['session_id'],
          'session_date': session['session_date'],
          'start_time': session['start_time'],
          'allowed_ops': session['allowed_ops'],
        };
      }).toList(growable: false);

      return countConsecutiveAbsencesFromRows(
        rows: normalized,
        currentSessionId: currentSessionId,
        beforeDateStr: beforeDateStr,
        beforeStartTime: beforeStartTime,
      );
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readConsecutiveAbsencesFromSqlite(
        groupId: groupId,
        currentSessionId: currentSessionId,
        beforeDateStr: beforeDateStr,
        beforeStartTime: beforeStartTime,
      );
    }
  }

  Future<Map<String, int>> _readConsecutiveAbsencesFromSqlite({
    required String groupId,
    required String currentSessionId,
    required String beforeDateStr,
    required String beforeStartTime,
  }) async {
    final db = _localDatabase;
    final rows = await db.readConsecutiveAbsencesForGroup(
      groupId: groupId,
      beforeDate: beforeDateStr,
    );

    return countConsecutiveAbsencesFromRows(
      rows: rows,
      currentSessionId: currentSessionId,
      beforeDateStr: beforeDateStr,
      beforeStartTime: beforeStartTime,
    );
  }

  /// حساب الغيابات المتتالية لكل طالب من قائمة صفوف مدمجة (Supabase أو SQLite).
  static Map<String, int> countConsecutiveAbsencesFromRows({
    required List<Map<String, dynamic>> rows,
    required String currentSessionId,
    required String beforeDateStr,
    required String beforeStartTime,
  }) {
    final filtered = <Map<String, dynamic>>[];
    for (final row in rows) {
      final sessionId = row['session_id'] as String?;
      if (sessionId == null || sessionId == currentSessionId) continue;

      final sessionDate = (row['session_date'] as String?)?.split('T').first;
      final startTime = row['start_time'] as String?;
      if (sessionDate == null || startTime == null) continue;

      final dateCmp = sessionDate.compareTo(beforeDateStr);
      if (dateCmp > 0) continue;
      if (dateCmp == 0 && startTime.compareTo(beforeStartTime) >= 0) continue;

      final rawOps = row['allowed_ops'];
      final Map<String, dynamic> opsMap;
      if (rawOps is Map<String, dynamic>) {
        opsMap = rawOps;
      } else if (rawOps is String) {
        opsMap = jsonDecode(rawOps) as Map<String, dynamic>;
      } else {
        opsMap = const <String, dynamic>{};
      }
      if (opsMap['attendance'] != true) continue;

      filtered.add({
        'student_id': row['student_id'] as String,
        'status': row['status'] as String,
        'session_date': sessionDate,
        'start_time': startTime,
      });
    }

    filtered.sort((a, b) {
      final dateCmp =
          (b['session_date'] as String).compareTo(a['session_date'] as String);
      if (dateCmp != 0) return dateCmp;
      return (b['start_time'] as String).compareTo(a['start_time'] as String);
    });

    final counts = <String, int>{};
    final stopped = <String>{};

    for (final row in filtered) {
      final studentId = row['student_id'] as String;
      if (stopped.contains(studentId)) continue;

      final status = row['status'] as String;
      if (status == AttendanceStatus.present.dbValue) {
        counts.putIfAbsent(studentId, () => 0);
        stopped.add(studentId);
      } else if (status == AttendanceStatus.absent.dbValue) {
        counts[studentId] = (counts[studentId] ?? 0) + 1;
      }
    }

    return counts;
  }
}
