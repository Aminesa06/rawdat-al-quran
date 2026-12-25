import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/constants/app_constants.dart';
import 'package:rawdat_al_quran/features/reports/data/monthly_report_pdf_service.dart';
import 'package:rawdat_al_quran/features/reports/domain/group_statistics.dart';
import 'package:rawdat_al_quran/features/reports/domain/reports_repository.dart';

void main() {
  Future<ByteData> loadFontAsset(String path) async {
    final bytes = await File(path).readAsBytes();
    return ByteData.sublistView(bytes);
  }

  test('generates sample_monthly_report.pdf with Arabic IBM Plex Sans font',
      () async {
    final service = MonthlyReportPdfService(
      assetLoader: loadFontAsset,
      logoLoader: loadFontAsset,
    );

    const stats = ReportsStatisticsResult(
      groups: [
        GroupStatistics(
          groupId: 'g-1',
          groupName: 'فوج سعيدي',
          totalStudents: 18,
          activeStudents: 17,
          attendanceRate: 0.92,
          averageStars: 4.6,
          totalMemorizedAyahs: 420,
          totalMemorizedPages: 280,
        ),
        GroupStatistics(
          groupId: 'g-2',
          groupName: 'فوج كرفوح ',
          totalStudents: 15,
          activeStudents: 15,
          attendanceRate: 0.95,
          averageStars: 4.8,
          totalMemorizedAyahs: 510,
          totalMemorizedPages: 180,
        ),
      ],
      totalStudents: 33,
      activeStudents: 32,
      overallAttendanceRate: 0.935,
      overallAverageStars: 4.7,
      totalMemorizedAyahs: 930,
      totalMemorizedPages: 460,
      studentsByProgress: [
        StudentProgressSummary(
          studentId: 's-1',
          studentName: 'سعيدي محمد أمين  ',
          groupId: 'g-1',
          memorizedAyahs: 120,
          memorizedPages: 170,
          attendanceRate: 1.0,
          averageStars: 5.0,
        ),
        StudentProgressSummary(
          studentId: 's-2',
          studentName: 'سعيدي لخضر ',
          groupId: 'g-2',
          memorizedAyahs: 110,
          memorizedPages: 180,
          attendanceRate: 0.95,
          averageStars: 4.8,
        ),
        StudentProgressSummary(
          studentId: 's-3',
          studentName: 'لخضر كرفوح',
          groupId: 'g-1',
          memorizedAyahs: 85,
          memorizedPages: 110,
          attendanceRate: 0.88,
          averageStars: 4.5,
        ),
      ],
    );

    final bytes = await service.generate(
      stats: stats,
      periodStart: DateTime(2026, 12, 1),
      periodEnd: DateTime(2026, 12, 31),
      schoolName: AppConstants.schoolName,
    );

    expect(bytes, isNotEmpty);
    expect(utf8.decode(bytes.take(5).toList()), '%PDF-');

    final outputFile = File('sample_monthly_report.pdf');
    await outputFile.writeAsBytes(bytes);
    expect(await outputFile.exists(), isTrue);
  });
}
