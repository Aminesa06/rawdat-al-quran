import 'dart:typed_data';
import '../../auth/domain/user_profile.dart';
import 'group_statistics.dart';
import 'school_report.dart';

class StudentProgressSummary {
  const StudentProgressSummary({
    required this.studentId,
    required this.studentName,
    required this.groupId,
    required this.memorizedAyahs,
    this.memorizedPages = 0,
    required this.attendanceRate,
    this.averageStars,
    this.periodPages = 0,
    this.totalPages = 0,
    this.isActive = true,
  });

  final String studentId;
  final String studentName;
  final String groupId;
  final int memorizedAyahs;
  final int memorizedPages;
  final double? attendanceRate;
  final double? averageStars;

  /// الصفحات الجديدة المحفوظة خلال فترة التقرير.
  final int periodPages;

  /// إجمالي الصفحات المحفوظة حتى نهاية الفترة.
  final int totalPages;
  final bool isActive;
}

class ReportsStatisticsResult {
  const ReportsStatisticsResult({
    required this.groups,
    required this.totalStudents,
    required this.activeStudents,
    this.overallAttendanceRate,
    this.overallAverageStars,
    required this.totalMemorizedAyahs,
    this.totalMemorizedPages = 0,
    this.periodPages = 0,
    required this.studentsByProgress,
  });

  final List<GroupStatistics> groups;
  final int totalStudents;
  final int activeStudents;
  final double? overallAttendanceRate;
  final double? overallAverageStars;
  final int totalMemorizedAyahs;
  final int totalMemorizedPages;
  final int periodPages;
  final List<StudentProgressSummary> studentsByProgress;
}

abstract class ReportsRepository {
  /// جلب إحصائيات المدرسة أو فوج محدد ضمن فترة زمنية.
  Future<ReportsStatisticsResult> fetchStatistics({
    required UserProfile user,
    required DateTime periodStart,
    required DateTime periodEnd,
    String? groupId,
  });

  /// جلب التقارير المحفوظة حسب الفترة والفوج وفق سياسات RLS.
  Future<List<SchoolReport>> fetchSavedReports({
    required UserProfile user,
    ReportPeriodType? reportType,
    String? groupId,
  });

  /// أرشفة التقرير الشهري: رفع PDF إلى Storage ثم حفظ السجل في جدول reports.
  Future<SchoolReport> archiveMonthlyReport({
    required UserProfile actor,
    required DateTime periodStart,
    required DateTime periodEnd,
    required Uint8List pdfBytes,
    required Map<String, dynamic> summaryData,
    ReportPeriodType reportType = ReportPeriodType.monthly,
    String? groupId,
  });

  /// تنزيل ملف PDF محفوظ لتقرير معيّن.
  Future<Uint8List> downloadReportPdf({
    required UserProfile user,
    required SchoolReport report,
  });
}
