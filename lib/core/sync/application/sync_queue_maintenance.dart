import '../../database/local_database.dart';
import '../domain/sync_failure_code.dart';
import '../domain/sync_queue_operation.dart';

const _localTables = <String, String>{
  'attendance': 'local_attendance',
  'memorization': 'local_memorization',
  'rating': 'local_ratings',
};

Future<List<SyncQueueOperation>> _readAll(LocalDatabase db, String userId) {
  return db.readSyncQueue(
    statuses: SyncQueueStatus.values.map((status) => status.dbValue),
    sessionUserId: userId,
  );
}

/// يعيد إلى الانتظار العمليات التي فشلت بسبب الشبكة فقط.
Future<void> requeueNetworkFailures(LocalDatabase db, String userId) async {
  for (final operation in await _readAll(db, userId)) {
    if (operation.status == SyncQueueStatus.failed &&
        operation.failureCode == SyncFailureCode.transientNetworkError.name) {
      await db.retryFailedSyncQueueOperation(
        operationId: operation.operationId,
        sessionUserId: userId,
      );
    }
  }
}

/// يعلّم السجلات المحلية المرسلة بأنها متزامنة ويحذفها من الطابور.
Future<void> finalizeSyncedOperations(LocalDatabase db, String userId) async {
  final operations = await _readAll(db, userId);
  final unsynced =
      operations.where((o) => o.status != SyncQueueStatus.synced).toList();

  for (final operation in operations) {
    if (operation.status != SyncQueueStatus.synced) continue;
    // عملية الحفظ تبقى ما دام قرينها (التقييم) لم يُرسل، والعكس.
    final partnerWaiting = operation.entityType != 'attendance' &&
        unsynced.any((other) =>
            other.entityType != 'attendance' &&
            other.createdAt == operation.createdAt);
    if (partnerWaiting) continue;

    final table = _localTables[operation.entityType];
    final hasNewerChange = unsynced.any((other) =>
        other.entityType == operation.entityType &&
        other.entityId == operation.entityId);
    if (table != null && !hasNewerChange) {
      final database = await db.database;
      await database.update(
        table,
        {'sync_status': 'synced'},
        where: 'owner_user_id = ? AND id = ?',
        whereArgs: [userId, operation.entityId],
      );
    }
    await db.deleteSyncedSyncQueueOperation(
      operationId: operation.operationId,
      sessionUserId: userId,
    );
  }
}
