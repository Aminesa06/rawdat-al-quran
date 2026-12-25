import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../data/supabase_staff_repository.dart';
import '../domain/staff_member.dart';
import '../domain/staff_repository.dart';

final staffRepositoryProvider = Provider<StaffRepository>((ref) {
  return SupabaseStaffRepository(
    supabase: ref.watch(supabaseClientProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
  );
});

final staffListProvider = FutureProvider.autoDispose
    .family<List<StaffMember>, String>((ref, query) async {
  return ref.watch(staffRepositoryProvider).fetchStaff(query: query);
});
