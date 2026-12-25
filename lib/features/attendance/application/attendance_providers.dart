import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/scoped_local_database_provider.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../../core/sync/application/sync_queue_providers.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_attendance_repository.dart';
import '../domain/attendance_record.dart';
import '../domain/attendance_repository.dart';

final attendanceRepositoryProvider = Provider<AttendanceRepository>((ref) {
  return SupabaseAttendanceRepository(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(scopedLocalDatabaseProvider),
    syncIdentity: ref.watch(syncIdentityProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
  );
});

final sessionAttendanceProvider = FutureProvider.autoDispose
    .family<List<AttendanceRecord>, String>((ref, sessionId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(attendanceRepositoryProvider).fetchAttendanceForSession(
        user: profile,
        sessionId: sessionId,
      );
});

typedef ConsecutiveAbsencesQuery = ({
  String groupId,
  String currentSessionId,
  DateTime beforeSessionDate,
  String beforeStartTime,
});

final consecutiveAbsencesProvider = FutureProvider.autoDispose
    .family<Map<String, int>, ConsecutiveAbsencesQuery>((ref, query) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const {};

  return ref
      .watch(attendanceRepositoryProvider)
      .fetchConsecutiveAbsencesForGroup(
        user: profile,
        groupId: query.groupId,
        currentSessionId: query.currentSessionId,
        beforeSessionDate: query.beforeSessionDate,
        beforeStartTime: query.beforeStartTime,
      );
});
