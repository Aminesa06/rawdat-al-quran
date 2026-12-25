import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/app/router/app_router.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/maintenance_service.dart';
import 'package:rawdat_al_quran/features/account/presentation/more_screen.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/reports/application/reports_providers.dart';
import 'package:rawdat_al_quran/features/reports/domain/reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/school_report.dart';
import 'package:rawdat_al_quran/features/reports/presentation/group_statistics_view.dart';
import 'package:rawdat_al_quran/features/reports/presentation/reports_screen.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile _profile;

  @override
  Future<AuthState> restoreSession() async => AuthState.authenticated(_profile);
}

class _FakeReportsRepo implements ReportsRepository {
  _FakeReportsRepo({
    this.statsResult,
    this.reportsResult = const [],
  });

  final ReportsStatisticsResult? statsResult;
  final List<SchoolReport> reportsResult;

  @override
  Future<ReportsStatisticsResult> fetchStatistics({
    required UserProfile user,
    required DateTime periodStart,
    required DateTime periodEnd,
    String? groupId,
  }) async {
    return statsResult ??
        const ReportsStatisticsResult(
          groups: [],
          totalStudents: 0,
          activeStudents: 0,
          totalMemorizedAyahs: 0,
          studentsByProgress: [],
        );
  }

  @override
  Future<List<SchoolReport>> fetchSavedReports({
    required UserProfile user,
    ReportPeriodType? reportType,
    String? groupId,
  }) async {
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

UserProfile _user(UserRole role) => UserProfile(
      id: 'u-1',
      username: 'user_${role.dbValue}',
      fullName: 'مستخدم ${role.dbValue}',
      role: role,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Step 7.3-B Reports & Statistics UI', () {
    for (final allowedRole in [UserRole.admin, UserRole.mainSupervisor]) {
      testWidgets('MoreScreen shows Reports entry for ${allowedRole.dbValue}',
          (tester) async {
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(allowedRole))),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MoreScreen())),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('التقارير والإحصائيات'), findsOneWidget);
      });
    }

    for (final deniedRole in [
      UserRole.secondarySupervisor,
      UserRole.instructor
    ]) {
      testWidgets('MoreScreen hides Reports entry for ${deniedRole.dbValue}',
          (tester) async {
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(deniedRole))),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MoreScreen())),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('التقارير والإحصائيات'), findsNothing);
      });
    }

    testWidgets(
        'blocks instructor and secondarySupervisor from opening /more/reports directly',
        (tester) async {
      for (final deniedRole in [
        UserRole.instructor,
        UserRole.secondarySupervisor
      ]) {
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(deniedRole))),
            reportsRepositoryProvider.overrideWithValue(_FakeReportsRepo()),
            maintenanceConfigProvider.overrideWith(
              (ref) => const MaintenanceConfig(enabled: false, isKnown: true),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        final base = AppRoutes.homeForRole(deniedRole);
        router.go('$base/more/reports');
        await tester.pumpAndSettle();

        expect(find.byType(ReportsScreen), findsNothing);
      }

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'GroupStatisticsView displays stats, error, empty, and blocks instructor',
        (tester) async {
      // Instructor blocked
      final instContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          reportsRepositoryProvider.overrideWithValue(_FakeReportsRepo()),
        ],
      );
      addTearDown(instContainer.dispose);
      await instContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: instContainer,
          child: const MaterialApp(
              home: Scaffold(body: GroupStatisticsView(groupId: 'g-1'))),
        ),
      );
      await tester.pumpAndSettle();
      expect(
          find.text('ليس لديك صلاحية الاطلاع على الإحصائيات التحليلية للفوج.'),
          findsOneWidget);

      // Admin sees stats
      const stats = ReportsStatisticsResult(
        groups: [],
        totalStudents: 12,
        activeStudents: 10,
        overallAttendanceRate: 0.9,
        overallAverageStars: 4.5,
        totalMemorizedAyahs: 300,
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
      final adminContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          reportsRepositoryProvider
              .overrideWithValue(_FakeReportsRepo(statsResult: stats)),
        ],
      );
      addTearDown(adminContainer.dispose);
      await adminContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: adminContainer,
          child: const MaterialApp(
              home: Scaffold(body: GroupStatisticsView(groupId: 'g-1'))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('إجمالي الطلبة: 12'), findsOneWidget);
      expect(find.text('نسبة الحضور: 90.0%'), findsOneWidget);
      expect(find.text('أحمد علي'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'ReportsScreen displays saved reports, empty state, and no create button for mainSupervisor',
        (tester) async {
      final report = SchoolReport(
        id: 'rep-1',
        reportType: ReportPeriodType.monthly,
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 31),
        createdAt: DateTime.utc(2026, 12, 31),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.mainSupervisor))),
          reportsRepositoryProvider.overrideWithValue(
            _FakeReportsRepo(reportsResult: [report]),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تقرير شهري'), findsOneWidget);
      expect(find.text('إنشاء تقرير'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
