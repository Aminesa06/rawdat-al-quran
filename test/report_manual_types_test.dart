import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/reports/data/monthly_report_pdf_service.dart';
import 'package:rawdat_al_quran/features/reports/data/supabase_reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/group_statistics.dart';
import 'package:rawdat_al_quran/features/reports/domain/reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/school_report.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart' as app_auth;
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeSupabaseClient extends Fake implements SupabaseClient {
  _FakeSupabaseClient(User user) : _auth = _FakeGoTrueClient(user);

  final GoTrueClient _auth;

  @override
  GoTrueClient get auth => _auth;
}

class _FakeGoTrueClient extends Fake implements GoTrueClient {
  _FakeGoTrueClient(this._user);

  final User _user;

  @override
  User? get currentUser => _user;
}

User _supabaseUser(String id) => User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-12-01T00:00:00.000Z',
    );

DirectWriteGuard _archiveGuard(SupabaseClient client) => DirectWriteGuard(
      authState: app_auth.AuthState.authenticated(_admin()),
      supabase: client,
      syncIdentity: const SyncIdentity('admin-1', canSyncRemotely: true),
    );

Future<ByteData> _font(String path) async {
  final bytes = await File(path).readAsBytes();
  return ByteData.sublistView(bytes);
}

UserProfile _admin() => UserProfile(
      id: 'admin-1',
      username: 'admin',
      fullName: 'الأدمن',
      role: UserRole.admin,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 1),
    );

const _stats = ReportsStatisticsResult(
  groups: [
    GroupStatistics(
        groupId: 'g1',
        groupName: 'فوج النور',
        totalStudents: 2,
        activeStudents: 2,
        attendanceRate: .9,
        averageStars: 4.5,
        totalMemorizedAyahs: 20)
  ],
  totalStudents: 2,
  activeStudents: 2,
  overallAttendanceRate: .9,
  overallAverageStars: 4.5,
  totalMemorizedAyahs: 20,
  studentsByProgress: [
    StudentProgressSummary(
        studentId: 's1',
        studentName: 'أحمد علي',
        groupId: 'g1',
        memorizedAyahs: 20,
        attendanceRate: .9,
        averageStars: 4.5)
  ],
);

void main() {
  test('generates non-empty Arabic PDF for all three report types', () async {
    final service =
        MonthlyReportPdfService(assetLoader: _font, logoLoader: _font);
    for (final type in ReportPeriodType.values) {
      final bytes = await service.generate(
        stats: _stats,
        periodStart: DateTime(2026, 1, 1),
        periodEnd: DateTime(2026, 12, 31),
        schoolName: 'مدرسة روضة القرآن',
        reportType: type,
      );
      expect(bytes, isNotEmpty);
      expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
    }
  });

  test('archives the selected report type and complete summary', () async {
    Map<String, dynamic>? inserted;
    final actor = _admin();
    final client = _FakeSupabaseClient(_supabaseUser(actor.id));
    final repo = SupabaseReportsRepository(
      supabase: client,
      quranService: QuranWarshService(
          assetLoader: () =>
              File('assets/quran/quran_warsh_604.json').readAsString()),
      directWriteGuard: _archiveGuard(client),
      duplicateChecker: (_, __, ___) async => false,
      storageUploader: (_, __) async {},
      reportInserter: (row) async {
        inserted = row;
        return {...row, 'id': 'r1', 'created_at': '2026-12-31T00:00:00Z'};
      },
    );
    await repo.archiveMonthlyReport(
      actor: actor,
      periodStart: DateTime(2026, 1, 1),
      periodEnd: DateTime(2026, 12, 31),
      pdfBytes: Uint8List.fromList([37, 80, 68, 70, 45]),
      summaryData: const {
        'total_students': 2,
        'attendance_rate': .9,
        'group_statistics': []
      },
      reportType: ReportPeriodType.annual,
    );
    expect(inserted?['report_type'], 'annual');
    expect(inserted?['period_start'], '2026-01-01');
    expect(inserted?['period_end'], '2026-12-31');
    expect(inserted?['summary_data'], containsPair('attendance_rate', .9));
  });
}
