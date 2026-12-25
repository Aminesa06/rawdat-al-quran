import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/scoped_local_database.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../auth/domain/user_profile.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../domain/group_session.dart';
import '../domain/schedules_repository.dart';
import '../domain/weekly_schedule.dart';

class ScheduleConflictException implements Exception {
  const ScheduleConflictException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UnauthorizedScheduleActionException implements Exception {
  const UnauthorizedScheduleActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ScheduleSessionNotFoundException implements Exception {
  const ScheduleSessionNotFoundException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseSchedulesRepository implements SchedulesRepository {
  SupabaseSchedulesRepository({
    required SupabaseClient? supabase,
    required ScopedLocalDatabase localDatabase,
    DirectWriteGuard? directWriteGuard,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _directWriteGuard = directWriteGuard;

  final SupabaseClient? _supabase;
  final ScopedLocalDatabase _localDatabase;
  final DirectWriteGuard? _directWriteGuard;

  void _validateActorMutation(String actorId) {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ الكتابة البعيدة دون حارس كتابة موثوق.',
      );
    }
    guard.validateRemote(
      actorId: actorId,
      operation: DirectWriteOperation.schedules,
    );
  }

  SupabaseClient _requireClient(String offlineMessage) {
    final client = _supabase;
    if (client == null) {
      throw OfflineOperationException(offlineMessage);
    }
    return client;
  }

  String _formatDate(DateTime date) => date.toIso8601String().split('T').first;

  @override
  Future<WeeklySchedule?> fetchWeeklySchedule({
    required UserProfile user,
    required String groupId,
    required DateTime weekStartDate,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedWeeklySchedule(groupId, weekStartDate);
    }

    try {
      final row = await client
          .from('weekly_schedules')
          .select()
          .eq('group_id', groupId)
          .eq('week_start_date', _formatDate(weekStartDate))
          .maybeSingle();

      if (row == null) return null;
      final schedule = WeeklySchedule.fromJson(row);
      await _cacheWeeklySchedule(schedule);
      return schedule;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedWeeklySchedule(groupId, weekStartDate);
    }
  }

  @override
  Future<List<GroupSession>> fetchSessionsBySchedule({
    required UserProfile user,
    required String weeklyScheduleId,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedSessionsBySchedule(weeklyScheduleId);
    }

    try {
      final rows = await client
          .from('sessions')
          .select()
          .eq('weekly_schedule_id', weeklyScheduleId)
          .order('session_date', ascending: true)
          .order('start_time', ascending: true);

      final sessions = (rows as List<dynamic>)
          .map((e) => GroupSession.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheSessions(sessions);
      return sessions;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedSessionsBySchedule(weeklyScheduleId);
    }
  }

  @override
  Future<List<GroupSession>> fetchGroupSessionsInRange({
    required UserProfile user,
    required String groupId,
    required DateTime fromDate,
    required DateTime toDate,
  }) async {
    final client = _supabase;
    if (client == null) {
      return _readCachedGroupSessionsInRange(groupId, fromDate, toDate);
    }

    try {
      final rows = await client
          .from('sessions')
          .select()
          .eq('group_id', groupId)
          .gte('session_date', _formatDate(fromDate))
          .lte('session_date', _formatDate(toDate))
          .order('session_date', ascending: true)
          .order('start_time', ascending: true);

      final sessions = (rows as List<dynamic>)
          .map((e) => GroupSession.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      await _cacheSessionsInRange(groupId, fromDate, toDate, sessions);
      return sessions;
    } on PostgrestException {
      rethrow;
    } catch (_) {
      return _readCachedGroupSessionsInRange(groupId, fromDate, toDate);
    }
  }

  @override
  Future<WeeklySchedule> createWeeklySchedule({
    required UserProfile actor,
    required String groupId,
    required DateTime weekStartDate,
    String? copiedFromWeekId,
  }) async {
    _validateActorMutation(actor.id);
    final client =
        _requireClient('يتطلب إنشاء الجدول الأسبوعي اتصالاً بالإنترنت.');
    try {
      final row = await client
          .from('weekly_schedules')
          .insert({
            'group_id': groupId,
            'week_start_date': _formatDate(weekStartDate),
            'copied_from_week_id': copiedFromWeekId,
            'created_by': actor.id,
          })
          .select()
          .single();

      final created = WeeklySchedule.fromJson(row);
      await _cacheWeeklySchedule(created);
      return created;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        throw const ScheduleConflictException(
          'يوجد جدول أسبوعي مسجل مسبقاً لهذا الفوج في نفس الأسبوع.',
        );
      }
      if (e.code == '42501') {
        throw const UnauthorizedScheduleActionException(
          'ليس لديك صلاحية إنشاء جدول أسبوعي لهذا الفوج.',
        );
      }
      rethrow;
    }
  }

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
  }) async {
    _validateActorMutation(actor.id);
    final effectiveOps = sessionType == SessionType.other
        ? const SessionAllowedOps(
            attendance: false,
            memorization: false,
            rating: false,
          )
        : allowedOps;
    final client = _requireClient('يتطلب إنشاء الحصة اتصالاً بالإنترنت.');
    try {
      final row = await client
          .from('sessions')
          .insert({
            'weekly_schedule_id': weeklyScheduleId,
            'group_id': groupId,
            'session_type': sessionType.dbValue,
            'allowed_ops': effectiveOps.toJson(),
            'session_date': _formatDate(sessionDate),
            'start_time': startTime,
            'end_time': endTime,
            'is_exceptional': isExceptional,
            'created_by': actor.id,
          })
          .select()
          .single();

      final created = GroupSession.fromJson(row);
      await _cacheSessions([created]);
      return created;
    } on PostgrestException catch (e) {
      if (e.code == '23P01') {
        throw const ScheduleConflictException(
          'يتعارض وقت الحصة مع حصة أخرى مسجلة لنفس الفوج.',
        );
      }
      if (e.code == '42501') {
        throw const UnauthorizedScheduleActionException(
          'ليس لديك صلاحية إنشاء حصة لهذا الفوج.',
        );
      }
      rethrow;
    }
  }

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
  }) async {
    _validateActorMutation(actor.id);
    final effectiveOps = sessionType == SessionType.other
        ? const SessionAllowedOps(
            attendance: false, memorization: false, rating: false)
        : allowedOps;
    final client = _requireClient('يتطلب تعديل الحصة اتصالاً بالإنترنت.');
    try {
      final row = await client
          .from('sessions')
          .update({
            'session_type': sessionType.dbValue,
            'allowed_ops': effectiveOps.toJson(),
            'session_date': _formatDate(sessionDate),
            'start_time': startTime,
            'end_time': endTime,
            'is_exceptional': isExceptional,
          })
          .eq('id', sessionId)
          .select()
          .single();

      final updated = GroupSession.fromJson(row);
      await _cacheSessions([updated]);
      return updated;
    } on PostgrestException catch (e) {
      if (e.code == '23P01') {
        throw const ScheduleConflictException(
          'يتعارض وقت الحصة مع حصة أخرى مسجلة لنفس الفوج.',
        );
      }
      if (e.code == '42501') {
        throw const UnauthorizedScheduleActionException(
          'ليس لديك صلاحية تعديل هذه الحصة.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteSession({
    required UserProfile actor,
    required String sessionId,
  }) async {
    _validateActorMutation(actor.id);
    final client = _requireClient('يتطلب حذف الحصة اتصالاً بالإنترنت.');
    try {
      final deletedRow = await client
          .from('sessions')
          .delete()
          .eq('id', sessionId)
          .select('id')
          .maybeSingle();

      if (deletedRow == null) {
        throw const ScheduleSessionNotFoundException(
          'الحصة المطلوب حذفها غير موجودة أو غير متاحة.',
        );
      }

      final db = _localDatabase;
      await db.delete(
        'local_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
      );
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedScheduleActionException(
          'ليس لديك صلاحية حذف هذه الحصة.',
        );
      }
      rethrow;
    }
  }

  Future<void> _cacheWeeklySchedule(WeeklySchedule schedule) async {
    final db = _localDatabase;
    await db.insert(
      'local_weekly_schedules',
      schedule.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<WeeklySchedule?> _readCachedWeeklySchedule(
    String groupId,
    DateTime weekStartDate,
  ) async {
    final db = _localDatabase;
    final rows = await db.query(
      'local_weekly_schedules',
      where: 'group_id = ? AND week_start_date = ?',
      whereArgs: [groupId, _formatDate(weekStartDate)],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return WeeklySchedule.fromSqliteMap(rows.first);
  }

  Future<void> _cacheSessions(List<GroupSession> sessions) async {
    if (sessions.isEmpty) return;
    final db = _localDatabase;
    final batch = db.batch();
    for (final session in sessions) {
      batch.insert(
        'local_sessions',
        session.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> _cacheSessionsInRange(
    String groupId,
    DateTime fromDate,
    DateTime toDate,
    List<GroupSession> sessions,
  ) async {
    final db = _localDatabase;
    final batch = db.batch();
    batch.delete(
      'local_sessions',
      where: 'group_id = ? AND session_date >= ? AND session_date <= ?',
      whereArgs: [groupId, _formatDate(fromDate), _formatDate(toDate)],
    );
    for (final session in sessions) {
      batch.insert(
        'local_sessions',
        session.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<GroupSession>> _readCachedSessionsBySchedule(
    String weeklyScheduleId,
  ) async {
    final db = _localDatabase;
    final rows = await db.query(
      'local_sessions',
      where: 'weekly_schedule_id = ?',
      whereArgs: [weeklyScheduleId],
      orderBy: 'session_date ASC, start_time ASC',
    );
    return rows.map(GroupSession.fromSqliteMap).toList(growable: false);
  }

  Future<List<GroupSession>> _readCachedGroupSessionsInRange(
    String groupId,
    DateTime fromDate,
    DateTime toDate,
  ) async {
    final db = _localDatabase;
    final rows = await db.query(
      'local_sessions',
      where: 'group_id = ? AND session_date >= ? AND session_date <= ?',
      whereArgs: [groupId, _formatDate(fromDate), _formatDate(toDate)],
      orderBy: 'session_date ASC, start_time ASC',
    );
    return rows.map(GroupSession.fromSqliteMap).toList(growable: false);
  }
}
