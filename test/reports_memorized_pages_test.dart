import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_progress_service.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';
import 'package:rawdat_al_quran/features/reports/data/supabase_reports_repository.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';

Student _student(String id, String groupId) => Student(
      id: id,
      studentCode: id,
      firstName: id,
      lastName: 'Test',
      birthDate: DateTime.utc(2015, 1, 1),
      guardianName: 'Guardian',
      guardianPhone: '0000000000',
      groupId: groupId,
      isActive: true,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

SchoolGroup _group(String id) => SchoolGroup(
      id: id,
      name: id,
      gender: GroupGender.male,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

Map<String, dynamic> _memorization(
  String id,
  String studentId,
  int ayahFrom,
  int ayahTo,
) => {
      'id': id,
      'session_id': 'session-$id',
      'student_id': studentId,
      'surah_number': 4,
      'ayah_from': ayahFrom,
      'ayah_to': ayahTo,
      'page_number': 100,
      'recorded_by': 'teacher-1',
      'recorded_at_device': '2026-12-18T09:00:00.000Z',
      'sessions': {'group_id': studentId == 's3' ? 'g2' : 'g1'},
    };

int _expectedCumulativePages(
  List<Map<String, dynamic>> rows,
  String studentId,
  QuranWarshData quranData,
) {
  final records = rows
      .where((row) => row['student_id'] == studentId)
      .map(MemorizationRecord.fromJson)
      .toList(growable: false);
  return const MemorizationProgressService()
      .calculate(records: records, quranData: quranData)
      .memorizedPages;
}

void main() {
  late QuranWarshData quranData;

  setUpAll(() async {
    quranData = await QuranWarshService(
      assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
    ).load();
  });

  test('uses cumulative pages per student, not one school-wide page count', () {
    final rows = [
      _memorization('m1', 's1', 134, 134),
      _memorization('m2', 's2', 134, 134),
      _memorization('m3', 's3', 140, 140),
    ];
    final result = SupabaseReportsRepository.computeStatistics(
      groups: [_group('g1'), _group('g2')],
      students: [_student('s1', 'g1'), _student('s2', 'g1'), _student('s3', 'g2')],
      attendanceRows: const [],
      ratingRows: const [],
      memorizationRows: rows,
      quranData: quranData,
    );

    final s1 = _expectedCumulativePages(rows, 's1', quranData);
    final s2 = _expectedCumulativePages(rows, 's2', quranData);
    final s3 = _expectedCumulativePages(rows, 's3', quranData);
    expect(result.studentsByProgress.map((s) => s.memorizedPages).toSet(), {s1, s3});
    expect(result.groups.firstWhere((g) => g.groupId == 'g1').totalMemorizedPages, s1 + s2);
    expect(result.groups.firstWhere((g) => g.groupId == 'g2').totalMemorizedPages, s3);
    expect(result.totalMemorizedPages, s1 + s2 + s3);
  });

  test('keeps cumulative ayah and page totals deduplicated per student', () {
    final rows = [
      _memorization('m1', 's1', 134, 135),
      _memorization('m2', 's1', 134, 135),
    ];
    final result = SupabaseReportsRepository.computeStatistics(
      groups: [_group('g1')],
      students: [_student('s1', 'g1')],
      attendanceRows: const [],
      ratingRows: const [],
      memorizationRows: rows,
      quranData: quranData,
    );

    final student = result.studentsByProgress.single;
    final expectedPages = _expectedCumulativePages(rows, 's1', quranData);
    final expectedProgress = const MemorizationProgressService().calculate(
      records: rows.map(MemorizationRecord.fromJson).toList(growable: false),
      quranData: quranData,
    );
    expect(student.memorizedPages, expectedPages);
    expect(student.memorizedAyahs, expectedProgress.memorizedAyahs);
    expect(result.totalMemorizedPages, expectedPages);
    expect(result.totalMemorizedAyahs, expectedProgress.memorizedAyahs);
    expect(result.groups.single.totalMemorizedPages, student.memorizedPages);
  });
}
