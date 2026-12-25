import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/reports/domain/group_statistics.dart';
import 'package:rawdat_al_quran/features/reports/domain/school_report.dart';

void main() {
  group('Step 7.1-B Reports Domain Models', () {
    test('ReportPeriodType maps database enum values accurately', () {
      expect(
        ReportPeriodType.values.map((e) => e.dbValue),
        ['monthly', 'annual', 'custom'],
      );
      expect(ReportPeriodType.fromDb('monthly'), ReportPeriodType.monthly);
      expect(ReportPeriodType.fromDb('annual'), ReportPeriodType.annual);
      expect(ReportPeriodType.fromDb('custom'), ReportPeriodType.custom);
    });

    test('SchoolReport converts to/from Supabase JSON', () {
      final json = {
        'id': 'rep-1',
        'report_type': 'monthly',
        'period_start': '2026-12-01',
        'period_end': '2026-12-31',
        'group_id': 'g-1',
        'storage_path': 'reports/2026-12.pdf',
        'summary_data': {'total_students': 25, 'attendance_rate': 0.92},
        'generated_by': 'u-admin',
        'is_auto': true,
        'created_at': '2026-12-31T23:59:00.000Z',
      };

      final report = SchoolReport.fromJson(json);
      expect(report.id, 'rep-1');
      expect(report.reportType, ReportPeriodType.monthly);
      expect(report.periodStart, DateTime(2026, 12, 1));
      expect(report.periodEnd, DateTime(2026, 12, 31));
      expect(report.groupId, 'g-1');
      expect(report.storagePath, 'reports/2026-12.pdf');
      expect(report.summaryData['total_students'], 25);
      expect(report.isAuto, isTrue);

      final out = report.toJson();
      expect(out['report_type'], 'monthly');
      expect(out['period_start'], '2026-12-01');
      expect(out['period_end'], '2026-12-31');
    });

    test('GroupStatistics holds section 14.1 metrics', () {
      const stats = GroupStatistics(
        groupId: 'g-1',
        groupName: 'فوج النور',
        totalStudents: 20,
        activeStudents: 18,
        attendanceRate: 0.85,
        averageStars: 4.4,
        totalMemorizedAyahs: 450,
        topStudentsCount: 5,
        needsFollowUpCount: 2,
      );

      expect(stats.groupId, 'g-1');
      expect(stats.totalStudents, 20);
      expect(stats.attendanceRate, 0.85);
      expect(stats.averageStars, 4.4);
    });
  });
}
