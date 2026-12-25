import '../../auth/domain/user_profile.dart';
import 'attendance_record.dart';

abstract class AttendanceRepository {
  /// جلب سجلات الحضور لحصة محددة.
  Future<List<AttendanceRecord>> fetchAttendanceForSession({
    required UserProfile user,
    required String sessionId,
  });

  /// حفظ سجل حضور جديد (مع دعم العمل دون اتصال عبر الكاش المحلي وطابور المزامنة).
  Future<AttendanceRecord> saveAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  });

  /// تحديث سجل حضور موجود.
  Future<AttendanceRecord> updateAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  });

  /// جلب عدد الغيابات المتتالية لطلبة فوج معيّن قبل الحصة الحالية.
  Future<Map<String, int>> fetchConsecutiveAbsencesForGroup({
    required UserProfile user,
    required String groupId,
    required String currentSessionId,
    required DateTime beforeSessionDate,
    required String beforeStartTime,
  });
}
