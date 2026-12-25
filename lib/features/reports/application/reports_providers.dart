import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../memorization/application/memorization_providers.dart';
import '../data/supabase_reports_repository.dart';
import '../domain/reports_repository.dart';
import '../domain/school_report.dart';

final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  return SupabaseReportsRepository(
    supabase: ref.watch(supabaseClientProvider),
    quranService: ref.watch(quranWarshServiceProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
  );
});

typedef ReportsStatisticsQuery = ({
  DateTime periodStart,
  DateTime periodEnd,
  String? groupId,
});

final reportsStatisticsProvider = FutureProvider.autoDispose
    .family<ReportsStatisticsResult?, ReportsStatisticsQuery>(
        (ref, query) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return null;

  return ref.watch(reportsRepositoryProvider).fetchStatistics(
        user: profile,
        periodStart: query.periodStart,
        periodEnd: query.periodEnd,
        groupId: query.groupId,
      );
});

typedef SavedReportsQuery = ({
  ReportPeriodType? reportType,
  String? groupId,
});

final savedReportsProvider = FutureProvider.autoDispose
    .family<List<SchoolReport>, SavedReportsQuery>((ref, query) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(reportsRepositoryProvider).fetchSavedReports(
        user: profile,
        reportType: query.reportType,
        groupId: query.groupId,
      );
});
