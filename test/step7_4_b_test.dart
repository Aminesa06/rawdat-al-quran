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

  final service = MonthlyReportPdfService(
    assetLoader: loadFontAsset,
    logoLoader: loadFontAsset,
  );

  group('Step 7.4-B MonthlyReportPdfService', () {
    test('loads IBM Plex Sans Arabic fonts and generates valid PDF bytes',
        () async {
      const stats = ReportsStatisticsResult(
        groups: [
          GroupStatistics(
            groupId: 'g-1',
            groupName: 'فوج النور',
            totalStudents: 20,
            activeStudents: 18,
            attendanceRate: 0.9,
            averageStars: 4.5,
            totalMemorizedAyahs: 320,
          ),
        ],
        totalStudents: 20,
        activeStudents: 18,
        overallAttendanceRate: 0.9,
        overallAverageStars: 4.5,
        totalMemorizedAyahs: 320,
        studentsByProgress: [
          StudentProgressSummary(
            studentId: 's-1',
            studentName: 'أحمد علي',
            groupId: 'g-1',
            memorizedAyahs: 50,
            attendanceRate: 1.0,
            averageStars: 5.0,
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
    });

    test('handles empty statistics safely with Arabic font', () async {
      const emptyStats = ReportsStatisticsResult(
        groups: [],
        totalStudents: 0,
        activeStudents: 0,
        totalMemorizedAyahs: 0,
        studentsByProgress: [],
      );

      final bytes = await service.generate(
        stats: emptyStats,
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 31),
        schoolName: AppConstants.schoolName,
      );

      expect(bytes, isNotEmpty);
      expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
    });

    test('throws MonthlyReportPdfFontException when font asset fails to load',
        () async {
      final brokenService = MonthlyReportPdfService(
        assetLoader: (_) async => throw Exception('missing font'),
      );

      const emptyStats = ReportsStatisticsResult(
        groups: [],
        totalStudents: 0,
        activeStudents: 0,
        totalMemorizedAyahs: 0,
        studentsByProgress: [],
      );

      await expectLater(
        brokenService.generate(
          stats: emptyStats,
          periodStart: DateTime(2026, 12, 1),
          periodEnd: DateTime(2026, 12, 31),
          schoolName: AppConstants.schoolName,
        ),
        throwsA(isA<MonthlyReportPdfFontException>()),
      );
    });
  });
}
