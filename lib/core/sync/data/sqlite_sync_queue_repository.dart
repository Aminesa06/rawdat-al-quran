import '../../database/local_database.dart';
import '../domain/sync_queue_operation.dart';
import '../domain/sync_queue_repository.dart';

class SqliteSyncQueueRepository implements SyncQueueRepository {
  const SqliteSyncQueueRepository(this._database);

  final LocalDatabase _database;

  @override
  Future<List<SyncQueueOperation>> readReady({
    required DateTime now,
    String? sessionUserId,
    int? limit,
  }) {
    return _database.readReadySyncQueue(
      now: now,
      sessionUserId: sessionUserId,
      limit: limit,
    );
  }

  @override
  Future<SyncQueueOperation?> claimNext({
    required DateTime now,
    String? sessionUserId,
  }) {
    return _database.claimNextReadySyncQueueOperation(
      now: now,
      sessionUserId: sessionUserId,
    );
  }

  @override
  Future<int> restoreStale(
      {required DateTime olderThan, String? sessionUserId}) {
    return _database.restoreStaleProcessingSyncQueue(
      olderThan: olderThan,
      sessionUserId: sessionUserId,
    );
  }

  @override
  Future<int> retryFailed(
      {required String operationId, required String sessionUserId}) {
    return _database.retryFailedSyncQueueOperation(
      operationId: operationId,
      sessionUserId: sessionUserId,
    );
  }

  @override
  Future<int> retryBlocked(
      {required String operationId, required String sessionUserId}) {
    return _database.retryBlockedSyncQueueOperation(
      operationId: operationId,
      sessionUserId: sessionUserId,
    );
  }

  @override
  Future<int> updateAttempt({
    required String operationId,
    required String sessionUserId,
    required int retryCount,
    required DateTime lastAttemptAt,
    DateTime? nextRetryAt,
    String? lastError,
    String? failureCode,
  }) {
    return _database.updateSyncQueueAttempt(
      operationId: operationId,
      sessionUserId: sessionUserId,
      retryCount: retryCount,
      lastAttemptAt: lastAttemptAt,
      nextRetryAt: nextRetryAt,
      lastError: lastError,
      failureCode: failureCode,
    );
  }

  @override
  Future<int> scheduleRetry({
    required String operationId,
    required String sessionUserId,
    required int retryCount,
    required DateTime lastAttemptAt,
    required DateTime nextRetryAt,
    String? lastError,
    String? failureCode,
  }) {
    return _database.scheduleSyncQueueRetry(
      operationId: operationId,
      sessionUserId: sessionUserId,
      retryCount: retryCount,
      lastAttemptAt: lastAttemptAt,
      nextRetryAt: nextRetryAt,
      lastError: lastError,
      failureCode: failureCode,
    );
  }

  @override
  Future<int> markSynced(
      {required String operationId,
      required String sessionUserId,
      DateTime? completedAt}) {
    return _database.updateSyncQueueStatus(
      operationId: operationId,
      sessionUserId: sessionUserId,
      status: SyncQueueStatus.synced.dbValue,
      completedAt: completedAt,
    );
  }

  @override
  Future<int> markFailed({
    required String operationId,
    required String sessionUserId,
    String? lastError,
    String? failureCode,
    DateTime? completedAt,
  }) {
    return _database.updateSyncQueueStatus(
      operationId: operationId,
      sessionUserId: sessionUserId,
      status: SyncQueueStatus.failed.dbValue,
      lastError: lastError,
      failureCode: failureCode,
      completedAt: completedAt,
    );
  }

  @override
  Future<int> markBlocked({
    required String operationId,
    required String sessionUserId,
    String? lastError,
    String? failureCode,
    DateTime? completedAt,
  }) {
    return _database.updateSyncQueueStatus(
      operationId: operationId,
      sessionUserId: sessionUserId,
      status: SyncQueueStatus.blocked.dbValue,
      lastError: lastError,
      failureCode: failureCode,
      completedAt: completedAt,
    );
  }

  @override
  Future<int> deleteSynced(
      {required String operationId, required String sessionUserId}) {
    return _database.deleteSyncedSyncQueueOperation(
      operationId: operationId,
      sessionUserId: sessionUserId,
    );
  }
}
