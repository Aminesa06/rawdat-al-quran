import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/reports/data/supabase_reports_repository.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _ThrowingSupabaseClient extends Fake implements SupabaseClient {
  _ThrowingSupabaseClient(this._error);
  final Object _error;

  @override
  SupabaseQueryBuilder from(String table) => throw _error;
}

UserProfile _admin() => UserProfile(
      id: 'u-1',
      username: 'admin_1',
      fullName: 'أدمن',
      role: UserRole.admin,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  late QuranWarshData quranData;
  final quranService = QuranWarshService(
    assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
  );

  setUpAll(() async {
    quranData = await quranService.load();
  });

  group('Step 7.2-B ReportsRepository & Statistics Calculation', () {
    test('rejects offline calls with OfflineOperationException', () async {
      final repo = SupabaseReportsRepository(
        supabase: null,
        quranService: quranService,
      );

      await expectLater(
        repo.fetchSavedReports(user: _admin()),
        throwsA(isA<OfflineOperationException>()),
      );
      await expectLater(
        repo.fetchStatistics(
          user: _admin(),
          periodStart: DateTime(2026, 12, 1),
          periodEnd: DateTime(2026, 12, 31),
        ),
        throwsA(isA<OfflineOperationException>()),
      );
    });

    test('maps PostgrestException 42501 to UnauthorizedReportActionException',
        () async {
      final repo = SupabaseReportsRepository(
        supabase: _ThrowingSupabaseClient(
          const PostgrestException(message: 'permission denied', code: '42501'),
        ),
        quranService: quranService,
      );

      await expectLater(
        repo.fetchSavedReports(user: _admin()),
        throwsA(isA<UnauthorizedReportActionException>()),
      );
      await expectLater(
        repo.fetchStatistics(
          user: _admin(),
          periodStart: DateTime(2026, 12, 1),
          periodEnd: DateTime(2026, 12, 31),
        ),
        throwsA(isA<UnauthorizedReportActionException>()),
      );
    });

    test('rejects a report period whose start is after its end', () async {
      final repo = SupabaseReportsRepository(
        supabase: _ThrowingSupabaseClient(
          const PostgrestException(message: 'should not query'),
        ),
        quranService: quranService,
      );

      await expectLater(
        repo.fetchStatistics(
          user: _admin(),
          periodStart: DateTime(2026, 12, 31),
          periodEnd: DateTime(2026, 12, 1),
        ),
        throwsA(isA<ReportArchiveException>()),
      );
    });

    test(
        'computes attendance for eligible sessions only, deduplicates ayahs, and returns null averageStars when no ratings exist',
        () {
      final groups = [
        SchoolGroup(
          id: 'g1',
          name: 'فوج النور',
          gender: GroupGender.male,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
      ];
      final students = [
        Student(
          id: 's1',
          studentCode: 'STU-000001',
          firstName: 'أحمد',
          lastName: 'علي',
          birthDate: DateTime(2015, 5, 1),
          guardianName: 'علي',
          guardianPhone: '0550123456',
          groupId: 'g1',
          isActive: true,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
      ];

      final attendanceRows = [
        {
          'student_id': 's1',
          'status': 'present',
          'sessions': {
            'group_id': 'g1',
            'session_date': '2026-12-10',
            'allowed_ops': {'attendance': true},
          },
        },
        {
          'student_id': 's1',
          'status': 'absent',
          'sessions': {
            'group_id': 'g1',
            'session_date': '2026-12-11',
            'allowed_ops': {'attendance': false}, // must be ignored
          },
        },
      ];

      final memorizationRows = [
        {
          'id': 'm1',
          'session_id': 'sess-1',
          'student_id': 's1',
          'surah_number': 114,
          'ayah_from': 1,
          'ayah_to': 6,
          'page_number': 604,
          'recorded_by': 'u-1',
          'recorded_at_device': '2026-12-10T09:00:00.000Z',
          'sessions': {'group_id': 'g1', 'session_date': '2026-12-10'},
        },
        {
          'id': 'm2',
          'session_id': 'sess-2',
          'student_id': 's1',
          'surah_number': 114,
          'ayah_from': 1,
          'ayah_to': 6, // duplicate ayahs
          'page_number': 604,
          'recorded_by': 'u-1',
          'recorded_at_device': '2026-12-12T09:00:00.000Z',
          'sessions': {'group_id': 'g1', 'session_date': '2026-12-12'},
        },
      ];

      final result = SupabaseReportsRepository.computeStatistics(
        groups: groups,
        students: students,
        attendanceRows: attendanceRows,
        memorizationRows: memorizationRows,
        ratingRows: const [],
        quranData: quranData,
      );

      expect(result.totalStudents, 1);
      expect(result.activeStudents, 1);
      expect(result.overallAttendanceRate, 1.0);
      expect(result.overallAverageStars, isNull);
      expect(result.totalMemorizedAyahs, 6);
      expect(result.totalMemorizedPages, 1);
      expect(result.groups.single.totalMemorizedPages, 1);
      expect(result.studentsByProgress.single.memorizedPages, 1);
      expect(result.studentsByProgress.first.averageStars, isNull);
    });
  });
}
