import 'sync_queue_operation.dart';

abstract interface class SyncQueueRepository {
  Future<List<SyncQueueOperation>> readReady({
    required DateTime now,
    String? sessionUserId,
    int? limit,
  });

  Future<SyncQueueOperation?> claimNext({
    required DateTime now,
    String? sessionUserId,
  });

  Future<int> restoreStale(
      {required DateTime olderThan, String? sessionUserId});

  Future<int> retryFailed(
      {required String operationId, required String sessionUserId});

  Future<int> retryBlocked(
      {required String operationId, required String sessionUserId});

  Future<int> updateAttempt({
    required String operationId,
    required String sessionUserId,
    required int retryCount,
    required DateTime lastAttemptAt,
    DateTime? nextRetryAt,
    String? lastError,
    String? failureCode,
  });

  Future<int> scheduleRetry({
    required String operationId,
    required String sessionUserId,
    required int retryCount,
    required DateTime lastAttemptAt,
    required DateTime nextRetryAt,
    String? lastError,
    String? failureCode,
  });

  Future<int> markSynced({
    required String operationId,
    required String sessionUserId,
    DateTime? completedAt,
  });

  Future<int> markFailed({
    required String operationId,
    required String sessionUserId,
    String? lastError,
    String? failureCode,
    DateTime? completedAt,
  });

  Future<int> markBlocked({
    required String operationId,
    required String sessionUserId,
    String? lastError,
    String? failureCode,
    DateTime? completedAt,
  });

  Future<int> deleteSynced(
      {required String operationId, required String sessionUserId});
}
