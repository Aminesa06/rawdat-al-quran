import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_operation.dart';

void main() {
  group('SyncQueueOperation', () {
    final recordedAt = DateTime.utc(2026, 1, 2, 9);
    final createdAt = DateTime.utc(2026, 1, 2, 9, 1);

    test('reads a legacy row with safe defaults', () {
      final operation = SyncQueueOperation.fromMap({
        'operation_id': 'mem_insert_1',
        'entity_type': 'memorization',
        'entity_id': '1',
        'operation_type': 'insert',
        'payload': '{"id":"1"}',
        'recorded_at_device': recordedAt.toIso8601String(),
        'status': 'pending',
        'retry_count': 0,
        'last_error': null,
        'created_at': createdAt.toIso8601String(),
      });

      expect(operation.isLegacy, isTrue);
      expect(operation.sessionUserId, isNull);
      expect(operation.payloadVersion, 1);
      expect(operation.payload, '{"id":"1"}');
    });

    test('round trips a new row without changing the payload', () {
      final operation = SyncQueueOperation(
        operationId: 'compound_1',
        entityType: 'memorization_with_rating',
        entityId: 'mem_1',
        operationType: 'insert',
        payload: '{"memorization":{"id":"mem_1"},"rating":{"id":"rat_1"}}',
        recordedAtDevice: recordedAt,
        status: SyncQueueStatus.processing,
        retryCount: 2,
        lastError: 'temporary failure',
        createdAt: createdAt,
        sessionUserId: 'user_1',
        startedAt: createdAt,
        nextRetryAt: DateTime.utc(2026, 1, 2, 9, 2),
        lastAttemptAt: createdAt,
        completedAt: null,
        failureCode: null,
        payloadVersion: 2,
      );

      final restored = SyncQueueOperation.fromMap(operation.toMap());

      expect(restored.operationId, operation.operationId);
      expect(restored.entityType, operation.entityType);
      expect(restored.payload, operation.payload);
      expect(restored.sessionUserId, 'user_1');
      expect(restored.payloadVersion, 2);
      expect(restored.retryCount, 2);
      expect(restored.status, SyncQueueStatus.processing);
    });

    test('identifies all supported states through the model', () {
      for (final status in ['pending', 'processing', 'synced', 'failed', 'blocked']) {
        final operation = SyncQueueOperation.fromMap({
          'operation_id': 'op_$status',
          'entity_type': 'attendance',
          'entity_id': 'entity_1',
          'operation_type': 'update',
          'payload': '{}',
          'recorded_at_device': recordedAt.toIso8601String(),
          'status': status,
          'retry_count': 0,
          'created_at': createdAt.toIso8601String(),
        });

        expect(operation.status.dbValue, status);
      }
    });

    test('rejects unknown states and negative retry counts', () {
      final base = <String, Object?>{
        'operation_id': 'invalid',
        'entity_type': 'attendance',
        'entity_id': 'entity_1',
        'operation_type': 'update',
        'payload': '{}',
        'recorded_at_device': recordedAt.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
      };

      expect(
        () => SyncQueueOperation.fromMap({...base, 'status': 'unknown'}),
        throwsFormatException,
      );
      expect(
        () => SyncQueueOperation.fromMap({
          ...base,
          'status': 'pending',
          'retry_count': -1,
        }),
        throwsFormatException,
      );
    });
  });
}
