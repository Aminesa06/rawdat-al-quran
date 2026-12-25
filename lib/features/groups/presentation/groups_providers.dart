import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/scoped_local_database_provider.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_groups_repository.dart';
import '../domain/group_instructor.dart';
import '../domain/groups_repository.dart';
import '../domain/school_group.dart';

final groupsRepositoryProvider = Provider<GroupsRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return SupabaseGroupsRepository(
    supabase: client,
    localDatabase: ref.watch(scopedLocalDatabaseProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
    secondaryGroupScopeChecker: (groupId) async {
      final profile = ref.read(authControllerProvider).profile;
      if (profile?.role != UserRole.secondarySupervisor) return true;
      final userId = client?.auth.currentUser?.id;
      if (userId == null || userId.isEmpty) return false;
      final rows = await client!
          .from('groups')
          .select('id')
          .eq('id', groupId)
          .eq('secondary_supervisor_id', userId)
          .limit(1);
      return (rows as List<dynamic>).isNotEmpty;
    },
  );
});

final groupsListProvider =
    FutureProvider.autoDispose<List<SchoolGroup>>((ref) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];
  return ref.watch(groupsRepositoryProvider).fetchGroupsForUser(profile);
});

final assignedGroupsProvider =
    FutureProvider.autoDispose<List<SchoolGroup>>((ref) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];
  return ref.watch(groupsRepositoryProvider).fetchAssignedGroups(profile);
});

final groupInstructorsProvider = FutureProvider.autoDispose
    .family<List<GroupInstructorDetail>, String>((ref, groupId) async {
  return ref.watch(groupsRepositoryProvider).fetchGroupInstructors(groupId);
});

final secondarySupervisorsProvider =
    FutureProvider.autoDispose<List<SecondarySupervisorOption>>((ref) async {
  return ref.watch(groupsRepositoryProvider).fetchActiveSecondarySupervisors();
});
