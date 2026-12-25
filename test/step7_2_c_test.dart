import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/network/supabase_provider.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/reports/application/reports_providers.dart';
import 'package:rawdat_al_quran/features/reports/data/supabase_reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/school_report.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile? _profile;

  @override
  Future<AuthState> restoreSession() async {
    if (_profile == null) {
      return const AuthState.unauthenticated();
    }
    return AuthState.authenticated(_profile);
  }
}

class _FakeReportsRepo implements ReportsRepository {
  _FakeReportsRepo({
    this.statsResult,
    this.reportsResult = const [],
    this.error,
  });

  final ReportsStatisticsResult? statsResult;
  final List<SchoolReport> reportsResult;
  final Object? error;

  int statsCalls = 0;
  int reportsCalls = 0;
  String? lastGroupId;

  @override
  Future<ReportsStatisticsResult> fetchStatistics({
    required UserProfile user,
    required DateTime periodStart,
    required DateTime periodEnd,
    String? groupId,
  }) async {
    statsCalls++;
    lastGroupId = groupId;
    if (error != null) throw error!;
    return statsResult!;
  }

  @override
  Future<List<SchoolReport>> fetchSavedReports({
    required UserProfile user,
    ReportPeriodType? reportType,
    String? groupId,
  }) async {
    reportsCalls++;
    lastGroupId = groupId;
    if (error != null) throw error!;
    return reportsResult;
  }

  @override
  Future<SchoolReport> archiveMonthlyReport({
    required UserProfile actor,
    required DateTime periodStart,
    required DateTime periodEnd,
    required Uint8List pdfBytes,
    required Map<String, dynamic> summaryData,
    ReportPeriodType reportType = ReportPeriodType.monthly,
    String? groupId,
  }) =>
      throw UnimplementedError();

  @override
  Future<Uint8List> downloadReportPdf({
    required UserProfile user,
    required SchoolReport report,
  }) =>
      throw UnimplementedError();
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
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final statsQuery = (
    periodStart: DateTime(2026, 12, 1),
    periodEnd: DateTime(2026, 12, 31),
    groupId: 'g-1',
  );

  final savedQuery = (
    reportType: ReportPeriodType.monthly,
    groupId: 'g-1',
  );

  group('Step 7.2-C Reports Providers', () {
    test('reportsRepositoryProvider provides SupabaseReportsRepository', () {
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(reportsRepositoryProvider),
        isA<SupabaseReportsRepository>(),
      );
    });

    test('returns null/empty without calling repo when unauthenticated',
        () async {
      final fakeRepo = _FakeReportsRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          reportsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(reportsStatisticsProvider(statsQuery).future),
          isNull);
      expect(await container.read(savedReportsProvider(savedQuery).future),
          isEmpty);
      expect(fakeRepo.statsCalls, 0);
      expect(fakeRepo.reportsCalls, 0);
    });

    test(
        'fetches statistics and saved reports when authenticated and exposes errors',
        () async {
      const stats = ReportsStatisticsResult(
        groups: [],
        totalStudents: 10,
        activeStudents: 9,
        totalMemorizedAyahs: 120,
        studentsByProgress: [],
      );
      final report = SchoolReport(
        id: 'rep-1',
        reportType: ReportPeriodType.monthly,
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 31),
        createdAt: DateTime.utc(2026, 12, 31),
      );
      final fakeRepo = _FakeReportsRepo(
        statsResult: stats,
        reportsResult: [report],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          reportsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final fetchedStats =
          await container.read(reportsStatisticsProvider(statsQuery).future);
      final fetchedReports =
          await container.read(savedReportsProvider(savedQuery).future);

      expect(fakeRepo.statsCalls, 1);
      expect(fakeRepo.reportsCalls, 1);
      expect(fetchedStats?.totalStudents, 10);
      expect(fetchedReports, hasLength(1));

      final errorRepo = _FakeReportsRepo(
        error: const UnauthorizedReportActionException('غير مصرح'),
      );
      final errorContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          reportsRepositoryProvider.overrideWithValue(errorRepo),
        ],
      );
      addTearDown(errorContainer.dispose);
      await errorContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await expectLater(
        errorContainer.read(reportsStatisticsProvider(statsQuery).future),
        throwsA(isA<UnauthorizedReportActionException>()),
      );
      expect(
        errorContainer.read(reportsStatisticsProvider(statsQuery)),
        isA<AsyncError<ReportsStatisticsResult?>>(),
      );
    });
  });
}
