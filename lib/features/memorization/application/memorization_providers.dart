import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/scoped_local_database_provider.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../../core/sync/application/sync_queue_providers.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/quran_warsh_service.dart';
import '../data/supabase_memorization_repository.dart';
import '../domain/memorization_record.dart';
import '../domain/memorization_repository.dart';

final quranWarshServiceProvider = Provider<QuranWarshService>((ref) {
  return QuranWarshService();
});

final memorizationRepositoryProvider = Provider<MemorizationRepository>((ref) {
  return SupabaseMemorizationRepository(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(scopedLocalDatabaseProvider),
    quranService: ref.watch(quranWarshServiceProvider),
    syncIdentity: ref.watch(syncIdentityProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
  );
});

final sessionMemorizationProvider = FutureProvider.autoDispose
    .family<List<MemorizationRecord>, String>((ref, sessionId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(memorizationRepositoryProvider).fetchMemorizationForSession(
        user: profile,
        sessionId: sessionId,
      );
});

final studentMemorizationProvider = FutureProvider.autoDispose
    .family<List<MemorizationRecord>, String>((ref, studentId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(memorizationRepositoryProvider).fetchMemorizationForStudent(
        user: profile,
        studentId: studentId,
      );
});
