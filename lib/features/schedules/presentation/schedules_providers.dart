import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/scoped_local_database_provider.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_schedules_repository.dart';
import '../domain/group_session.dart';
import '../domain/schedules_repository.dart';
import '../domain/weekly_schedule.dart';

final schedulesRepositoryProvider = Provider<SchedulesRepository>((ref) {
  return SupabaseSchedulesRepository(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(scopedLocalDatabaseProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
  );
});

typedef WeeklyScheduleQuery = ({String groupId, DateTime weekStartDate});

final weeklyScheduleProvider = FutureProvider.autoDispose
    .family<WeeklySchedule?, WeeklyScheduleQuery>((ref, query) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return null;

  return ref.watch(schedulesRepositoryProvider).fetchWeeklySchedule(
        user: profile,
        groupId: query.groupId,
        weekStartDate: query.weekStartDate,
      );
});

final scheduleSessionsProvider = FutureProvider.autoDispose
    .family<List<GroupSession>, String>((ref, weeklyScheduleId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(schedulesRepositoryProvider).fetchSessionsBySchedule(
        user: profile,
        weeklyScheduleId: weeklyScheduleId,
      );
});

typedef GroupSessionsRangeQuery = ({
  String groupId,
  DateTime fromDate,
  DateTime toDate,
});

final groupSessionsInRangeProvider = FutureProvider.autoDispose
    .family<List<GroupSession>, GroupSessionsRangeQuery>((ref, query) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(schedulesRepositoryProvider).fetchGroupSessionsInRange(
        user: profile,
        groupId: query.groupId,
        fromDate: query.fromDate,
        toDate: query.toDate,
      );
});
