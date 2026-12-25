import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../database/local_database.dart';
import '../domain/sync_execution_result.dart';
import '../domain/sync_failure_code.dart';
import '../domain/sync_operation_executor.dart';
import '../domain/sync_queue_operation.dart';

/// يرسل عمليات الطابور المحلي إلى Supabase. إعادة إرسال نفس العملية آمنة.
/// لا يرمي استثناءات: كل خطأ يتحول إلى نتيجة حتى لا تبقى العملية عالقة.
class SupabaseSyncOperationExecutor implements SyncOperationExecutor {
  const SupabaseSyncOperationExecutor({
    required SupabaseClient? supabase,
    required LocalDatabase localDatabase,
  })  : _supabase = supabase,
        _localDatabase = localDatabase;

  final SupabaseClient? _supabase;
  final LocalDatabase _localDatabase;

  @override
  Future<SyncExecutionResult> execute(SyncQueueOperation operation) async {
    final client = _supabase;
    if (client == null) return _network();

    try {
      final payload = jsonDecode(operation.payload) as Map<String, dynamic>;
      return switch (operation.entityType) {
        'attendance' => await _attendance(client, operation, payload),
        'memorization' || 'rating' => await _memorization(
            client,
            operation,
            payload,
          ),
        _ => _invalid(),
      };
    } on PostgrestException catch (e) {
      return _fromPostgrest(e);
    } on FormatException {
      return _invalid();
    } on TypeError {
      return _invalid();
    } catch (_) {
      return _network();
    }
  }

  Future<SyncExecutionResult> _attendance(
    SupabaseClient client,
    SyncQueueOperation operation,
    Map<String, dynamic> payload,
  ) async {
    if (operation.operationType == 'insert') {
      try {
        await client.from('attendance').insert(payload);
      } on PostgrestException catch (e) {
        // انتهت الحصة: نجرب مهلة الإرسال دون اتصال.
        if (e.code == '42501') {
          await _offlineAttendance(client, operation, payload);
          return SyncExecutionResult.success();
        }
        if (e.code != '23505') rethrow;
        final existing = await client
            .from('attendance')
            .select('id')
            .eq('session_id', payload['session_id'] as String)
            .eq('student_id', payload['student_id'] as String)
            .maybeSingle();
        // نفس المعرف: وصل السجل في محاولة سابقة.
        if (existing?['id'] != operation.entityId) {
          return SyncExecutionResult.conflict(
            safeMessage: 'سجل حضور آخر موجود لنفس الطالب والحصة',
          );
        }
      }
      return SyncExecutionResult.success();
    }

    final updated = await client
        .from('attendance')
        .update({
          'status': payload['status'],
          'source': payload['source'],
          'absence_note': payload['absence_note'],
          'is_late_entry': payload['is_late_entry'],
          'updated_by': payload['updated_by'],
        })
        .eq('id', operation.entityId)
        .select('id');
    if (updated.isNotEmpty) return SyncExecutionResult.success();

    final existing = await client
        .from('attendance')
        .select('id')
        .eq('id', operation.entityId)
        .maybeSingle();
    // السطر موجود ولم يتعدل: منعته الصلاحيات. غير موجود: الإدراج لم يصل بعد.
    if (existing != null) {
      await _offlineAttendance(client, operation, payload);
      return SyncExecutionResult.success();
    }
    return SyncExecutionResult.transientFailure(
      failureCode: SyncFailureCode.serverError,
      safeMessage: 'سجل الحضور الأصلي لم يُرسل بعد',
    );
  }

  /// يقبله الخادم إن سُجل أثناء الحصة ووصل خلال 24 ساعة من نهايتها.
  /// وقت التسجيل هو وقت إدخال العملية في الطابور (ساعة الهاتف).
  Future<void> _offlineAttendance(
    SupabaseClient client,
    SyncQueueOperation operation,
    Map<String, dynamic> payload,
  ) async {
    await client.rpc('sync_offline_attendance', params: {
      'p_id': operation.entityId,
      'p_session_id': payload['session_id'],
      'p_student_id': payload['student_id'],
      'p_status': payload['status'],
      'p_absence_note': payload['absence_note'],
      'p_recorded_at_device': payload['recorded_at_device'],
      'p_action_at': operation.createdAt.toUtc().toIso8601String(),
      'p_is_update': operation.operationType == 'update',
    });
  }

  /// الحفظ والتقييم يُرسلان معًا: العمليتان تشتركان في created_at.
  Future<SyncExecutionResult> _memorization(
    SupabaseClient client,
    SyncQueueOperation operation,
    Map<String, dynamic> payload,
  ) async {
    final isMemorization = operation.entityType == 'memorization';
    final queue = await _localDatabase.readSyncQueue(
      statuses: SyncQueueStatus.values.map((status) => status.dbValue),
      sessionUserId: operation.sessionUserId!,
    );
    final partners = queue.where((other) =>
        other.entityType == (isMemorization ? 'rating' : 'memorization') &&
        other.operationType == operation.operationType &&
        other.createdAt == operation.createdAt);
    if (partners.isEmpty) return _invalid();

    final other =
        jsonDecode(partners.first.payload) as Map<String, dynamic>;
    final memorization = isMemorization ? payload : other;
    final rating = isMemorization ? other : payload;

    final params = <String, dynamic>{
      'p_memorization_id': memorization['id'],
      'p_rating_id': rating['id'],
      'p_session_id': memorization['session_id'],
      'p_student_id': memorization['student_id'],
      'p_surah_number': memorization['surah_number'],
      'p_ayah_from': memorization['ayah_from'],
      'p_ayah_to': memorization['ayah_to'],
      'p_page_number': memorization['page_number'],
      'p_stars': rating['stars'],
      'p_comment': rating['comment'],
      'p_recorded_at_device': memorization['recorded_at_device'],
      'p_is_late_entry': memorization['is_late_entry'],
    };
    try {
      await client.rpc('save_memorization_with_rating', params: params);
    } on PostgrestException catch (e) {
      if (e.code != '42501') rethrow;
      await client.rpc('save_memorization_with_rating', params: {
        ...params,
        'p_action_at': operation.createdAt.toUtc().toIso8601String(),
      });
    }
    return SyncExecutionResult.success();
  }

  SyncExecutionResult _fromPostgrest(PostgrestException e) {
    final code = e.code ?? '';
    if (code == '42501') return _denied();
    if (code == '23505') {
      return SyncExecutionResult.conflict(safeMessage: 'سجل مكرر على الخادم');
    }
    // بيانات مرفوضة (فئتا 22 و23 في PostgreSQL).
    if (code.startsWith('22') || code.startsWith('23')) return _invalid();
    return SyncExecutionResult.transientFailure(
      failureCode: SyncFailureCode.serverError,
      safeMessage: 'خطأ في الخادم ($code)',
    );
  }

  SyncExecutionResult _network() => SyncExecutionResult.transientFailure(
        failureCode: SyncFailureCode.transientNetworkError,
        safeMessage: 'تعذر الاتصال بالخادم',
      );

  SyncExecutionResult _denied() => SyncExecutionResult.permanentFailure(
        failureCode: SyncFailureCode.permissionDenied,
        safeMessage: 'رفض الخادم العملية: لا توجد صلاحية',
      );

  SyncExecutionResult _invalid() => SyncExecutionResult.permanentFailure(
        failureCode: SyncFailureCode.invalidData,
        safeMessage: 'بيانات غير صالحة',
      );
}
