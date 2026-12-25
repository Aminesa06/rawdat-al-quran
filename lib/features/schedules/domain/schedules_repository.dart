import '../../auth/domain/user_profile.dart';
import 'group_session.dart';
import 'weekly_schedule.dart';

abstract class SchedulesRepository {
  /// جلب الجدول الأسبوعي لفوج في أسبوع محدد (يبدأ من weekStartDate)، أو null إذا لم يُنشأ بعد.
  Future<WeeklySchedule?> fetchWeeklySchedule({
    required UserProfile user,
    required String groupId,
    required DateTime weekStartDate,
  });

  /// جلب حصص جدول أسبوعي محدد.
  Future<List<GroupSession>> fetchSessionsBySchedule({
    required UserProfile user,
    required String weeklyScheduleId,
  });

  /// جلب حصص فوج خلال فترة زمنية محددة (من fromDate إلى toDate).
  Future<List<GroupSession>> fetchGroupSessionsInRange({
    required UserProfile user,
    required String groupId,
    required DateTime fromDate,
    required DateTime toDate,
  });

  /// إنشاء جدول أسبوعي جديد لفوج في أسبوع محدد (يحترم قيد عدم تكرار الفوج والأسبوع).
  Future<WeeklySchedule> createWeeklySchedule({
    required UserProfile actor,
    required String groupId,
    required DateTime weekStartDate,
    String? copiedFromWeekId,
  });

  /// إنشاء حصة جديدة (يحترم قيد عدم تداخل الأوقات لنفس الفوج).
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
  });

  /// تعديل حصة موجودة (يعدّل هذه الحصة فقط دون التأثير على بقية أيام الجدول).
  Future<GroupSession> updateSession({
    required UserProfile actor,
    required String sessionId,
    required SessionType sessionType,
    required SessionAllowedOps allowedOps,
    required DateTime sessionDate,
    required String startTime,
    required String endTime,
    required bool isExceptional,
  });

  /// حذف حصة موجودة.
  Future<void> deleteSession({
    required UserProfile actor,
    required String sessionId,
  });
}
