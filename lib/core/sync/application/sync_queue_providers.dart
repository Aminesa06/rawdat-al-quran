import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../database/local_database.dart';
import '../../network/supabase_provider.dart';
import '../../widgets/sync_status_badge.dart';
import '../../../features/auth/presentation/auth_controller.dart';
import '../../../features/auth/domain/auth_state.dart';
import '../data/sqlite_sync_queue_repository.dart';
import '../data/supabase_sync_operation_executor.dart';
import '../domain/sync_identity.dart';
import '../domain/sync_operation_executor.dart';
import '../domain/sync_queue_operation.dart';
import '../domain/sync_queue_repository.dart';
import 'sync_queue_coordinator.dart';

final syncQueueRepositoryProvider = Provider<SyncQueueRepository>((ref) {
  return SqliteSyncQueueRepository(ref.watch(localDatabaseProvider));
});

final syncIdentityProvider = Provider<SyncIdentity>((ref) {
  final authState = ref.watch(authControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  final applicationUserId = authState.profile?.id;
  final remoteUserId = client?.auth.currentUser?.id;
  final isOnlineAuthenticated = authState.status == AuthStatus.authenticated &&
      !authState.isOfflineSession &&
      applicationUserId != null &&
      remoteUserId == applicationUserId;
  return SyncIdentity(
    applicationUserId,
    canSyncRemotely: isOnlineAuthenticated,
  );
});

final syncOperationExecutorProvider = Provider<SyncOperationExecutor>((ref) {
  return SupabaseSyncOperationExecutor(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(localDatabaseProvider),
  );
});

final syncQueueCoordinatorProvider = Provider<SyncQueueCoordinator>((ref) {
  final coordinator = SyncQueueCoordinator(
    repository: ref.watch(syncQueueRepositoryProvider),
    executor: ref.watch(syncOperationExecutorProvider),
    identity: ref.watch(syncIdentityProvider),
  );
  ref.onDispose(coordinator.stop);
  return coordinator;
});

SyncBadgeStatus resolveSyncBadgeStatus(
  Iterable<SyncQueueOperation> operations,
) {
  if (operations.any((operation) =>
      operation.status == SyncQueueStatus.failed ||
      operation.status == SyncQueueStatus.blocked)) {
    return SyncBadgeStatus.failed;
  }
  if (operations.any((operation) =>
      operation.status == SyncQueueStatus.pending ||
      operation.status == SyncQueueStatus.processing)) {
    return SyncBadgeStatus.pending;
  }
  return SyncBadgeStatus.synced;
}

final syncBadgeStatusProvider =
    StreamProvider.autoDispose<SyncBadgeStatus>((ref) async* {
  final database = ref.watch(localDatabaseProvider);
  final identity = ref.watch(syncIdentityProvider);
  final userId = identity.currentUserId?.trim();

  if (userId == null || userId.isEmpty) {
    yield SyncBadgeStatus.synced;
    return;
  }

  while (true) {
    try {
      final operations = await database.readSyncQueue(
        statuses: SyncQueueStatus.values.map((status) => status.dbValue),
        sessionUserId: userId,
      );
      yield resolveSyncBadgeStatus(operations);
    } catch (_) {
      yield SyncBadgeStatus.failed;
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
});
