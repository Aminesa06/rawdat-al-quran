import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart' as app_auth;
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/reports/application/reports_providers.dart';
import 'package:rawdat_al_quran/features/reports/data/supabase_reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/reports_repository.dart';
import 'package:rawdat_al_quran/features/reports/domain/school_report.dart';
import 'package:rawdat_al_quran/features/reports/presentation/reports_screen.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile _profile;

  @override
  Future<app_auth.AuthState> restoreSession() async =>
      app_auth.AuthState.authenticated(_profile);
}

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
      createdAt: '2026-12-18T00:00:00.000Z',
    );

DirectWriteGuard _archiveGuard(SupabaseClient client) {
  final profile = _user(UserRole.admin);
  const identity = SyncIdentity('u-1', canSyncRemotely: true);
  return DirectWriteGuard(
    authState: app_auth.AuthState.authenticated(profile),
    supabase: client,
    syncIdentity: identity,
  );
}

class _FakeReportsRepo implements ReportsRepository {
  _FakeReportsRepo();

  @override
  Future<ReportsStatisticsResult> fetchStatistics({
    required UserProfile user,
    required DateTime periodStart,
    required DateTime periodEnd,
    String? groupId,
  }) async =>
      const ReportsStatisticsResult(
        groups: [],
        totalStudents: 5,
        activeStudents: 5,
        totalMemorizedAyahs: 50,
        studentsByProgress: [],
      );

  @override
  Future<List<SchoolReport>> fetchSavedReports({
    required UserProfile user,
    ReportPeriodType? reportType,
    String? groupId,
  }) async =>
      const [];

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
  }) async =>
      Uint8List.fromList([1, 2, 3]);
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

  final quranService = QuranWarshService(
    assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
  );

  group('Step 7.5-B Report Archiving', () {
    test('archiveMonthlyReport uploads PDF and creates report record',
        () async {
      String? uploadedPath;
      Map<String, dynamic>? insertedRow;
      final actor = _user(UserRole.admin);
      final client = _FakeSupabaseClient(_supabaseUser(actor.id));

      final repo = SupabaseReportsRepository(
        supabase: client,
        quranService: quranService,
        directWriteGuard: _archiveGuard(client),
        duplicateChecker: (_, __, ___) async => false,
        storageUploader: (path, bytes) async {
          uploadedPath = path;
        },
        reportInserter: (row) async {
          insertedRow = row;
          return {
            ...row,
            'id': 'rep-1',
            'created_at': '2026-12-31T23:59:00.000Z',
          };
        },
      );

      final report = await repo.archiveMonthlyReport(
        actor: actor,
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 31),
        pdfBytes: Uint8List.fromList([37, 80, 68, 70, 45]),
        summaryData: {'total_students': 10},
      );

      expect(uploadedPath, isNotNull);
      expect(insertedRow?['storage_path'], uploadedPath);
      expect(report.id, 'rep-1');
    });

    test('cleans up uploaded PDF if inserting report record fails', () async {
      String? removedPath;
      final actor = _user(UserRole.admin);
      final client = _FakeSupabaseClient(_supabaseUser(actor.id));

      final repo = SupabaseReportsRepository(
        supabase: client,
        quranService: quranService,
        directWriteGuard: _archiveGuard(client),
        duplicateChecker: (_, __, ___) async => false,
        storageUploader: (_, __) async {},
        storageRemover: (path) async {
          removedPath = path;
        },
        reportInserter: (_) async => throw Exception('db insert failed'),
      );

      await expectLater(
        repo.archiveMonthlyReport(
          actor: actor,
          periodStart: DateTime(2026, 12, 1),
          periodEnd: DateTime(2026, 12, 31),
          pdfBytes: Uint8List.fromList([1, 2, 3]),
          summaryData: const {},
        ),
        throwsException,
      );
      expect(removedPath, isNotNull);
    });

    test('prevents duplicate archiving for same period and group', () async {
      final actor = _user(UserRole.admin);
      final client = _FakeSupabaseClient(_supabaseUser(actor.id));
      final repo = SupabaseReportsRepository(
        supabase: client,
        quranService: quranService,
        directWriteGuard: _archiveGuard(client),
        duplicateChecker: (_, __, ___) async => true,
        storageUploader: (_, __) async {},
        reportInserter: (_) async => const {},
      );

      await expectLater(
        repo.archiveMonthlyReport(
          actor: actor,
          periodStart: DateTime(2026, 12, 1),
          periodEnd: DateTime(2026, 12, 31),
          pdfBytes: Uint8List.fromList([1, 2, 3]),
          summaryData: const {},
        ),
        throwsA(isA<DuplicateReportArchiveException>()),
      );
    });

    test('downloads archived PDF and rejects instructor', () async {
      final expectedBytes = Uint8List.fromList([37, 80, 68, 70, 45]);
      final repo = SupabaseReportsRepository(
        supabase: null,
        quranService: quranService,
        storageDownloader: (_) async => expectedBytes,
      );

      final report = SchoolReport(
        id: 'rep-1',
        reportType: ReportPeriodType.monthly,
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 31),
        storagePath: 'monthly/school/2026-12.pdf',
        createdAt: DateTime.utc(2026, 12, 31),
      );

      final bytes = await repo.downloadReportPdf(
        user: _user(UserRole.mainSupervisor),
        report: report,
      );
      expect(bytes, expectedBytes);

      await expectLater(
        repo.downloadReportPdf(
            user: _user(UserRole.instructor), report: report),
        throwsA(isA<UnauthorizedReportActionException>()),
      );
    });

    testWidgets('ReportsScreen shows archive button for admin', (tester) async {
      final adminContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          reportsRepositoryProvider.overrideWithValue(_FakeReportsRepo()),
        ],
      );
      addTearDown(adminContainer.dispose);
      await adminContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: adminContainer,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('أرشفة التقرير'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('ReportsScreen hides archive button for mainSupervisor',
        (tester) async {
      final mainContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.mainSupervisor))),
          reportsRepositoryProvider.overrideWithValue(_FakeReportsRepo()),
        ],
      );
      addTearDown(mainContainer.dispose);
      await mainContainer
          .read(authControllerProvider.notifier)
          .restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: mainContainer,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('أرشفة التقرير'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
