import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/supabase_provider.dart';
import '../sync/application/sync_queue_providers.dart';
import '../../features/auth/presentation/auth_controller.dart';
import 'direct_write_guard.dart';

final directWriteGuardProvider = Provider<DirectWriteGuard>((ref) {
  return DirectWriteGuard(
    authState: ref.watch(authControllerProvider),
    supabase: ref.watch(supabaseClientProvider),
    syncIdentity: ref.watch(syncIdentityProvider),
    authStateReader: () => ref.read(authControllerProvider),
    syncIdentityReader: () => ref.read(syncIdentityProvider),
  );
});
