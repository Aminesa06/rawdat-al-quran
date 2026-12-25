import 'package:flutter_test/flutter_test.dart';

import 'package:rawdat_al_quran/core/sync/application/sync_queue_providers.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_operation.dart';
import 'package:rawdat_al_quran/core/widgets/sync_status_badge.dart';

SyncQueueOperation operation(SyncQueueStatus status) => SyncQueueOperation(
      operationId: 'operation-$status',
      entityType: 'student',
      entityId: 'student-1',
      operationType: 'update',
      payload: '{}',
      recordedAtDevice: DateTime.utc(2026, 1, 1),
      status: status,
      retryCount: 0,
      lastError: null,
      createdAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  test('pending operations produce a pending badge', () {
    expect(
      resolveSyncBadgeStatus([operation(SyncQueueStatus.pending)]),
      SyncBadgeStatus.pending,
    );
  });

  test('failed and blocked operations produce a failed badge', () {
    expect(
      resolveSyncBadgeStatus([operation(SyncQueueStatus.failed)]),
      SyncBadgeStatus.failed,
    );
    expect(
      resolveSyncBadgeStatus([operation(SyncQueueStatus.blocked)]),
      SyncBadgeStatus.failed,
    );
  });

  test('an empty or synced queue produces a synced badge', () {
    expect(resolveSyncBadgeStatus(const []), SyncBadgeStatus.synced);
    expect(
      resolveSyncBadgeStatus([operation(SyncQueueStatus.synced)]),
      SyncBadgeStatus.synced,
    );
  });
}
