import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_queue_coordinator.dart';
import 'package:rawdat_al_quran/core/sync/data/sqlite_sync_queue_repository.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_execution_result.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_failure_code.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_operation_executor.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_operation.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';

const _testIdentity = SyncIdentity('user-1', canSyncRemotely: true);

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory directory;
  late LocalDatabase database;
  late SqliteSyncQueueRepository repository;
  final baseTime = DateTime.utc(2026, 1, 2, 12);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('coordinator_sqlite_');
    database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${directory.path}${Platform.pathSeparator}queue.db',
    );
    repository = SqliteSyncQueueRepository(database);
  });

  tearDown(() async {
    await database.close();
    if (directory.existsSync()) await directory.delete(recursive: true);
  });

  Future<void> insert({
    required String id,
    required String status,
    String payload = '{"id":"operation"}',
    String entityType = 'memorization',
    String operationType = 'insert',
    String? sessionUserId = 'user-1',
    int retryCount = 0,
    String? nextRetryAt,
    String? startedAt,
    String? lastAttemptAt,
    String? lastError,
  }) async {
    final db = await database.database;
    await db.insert('sync_queue', {
      'operation_id': id,
      'entity_type': entityType,
      'entity_id': id,
      'operation_type': operationType,
      'payload': payload,
      'recorded_at_device': '2026-01-02T11:00:00.000Z',
      'status': status,
      'retry_count': retryCount,
      'last_error': lastError,
      'created_at': '2026-01-02T09:00:00.000Z',
      'started_at': startedAt,
      'next_retry_at': nextRetryAt,
      'last_attempt_at': lastAttemptAt,
      'session_user_id': sessionUserId,
    });
  }

  Future<Map<String, Object?>> row(String id) async {
    final rows = await (await database.database).query(
      'sync_queue',
      where: 'operation_id = ?',
      whereArgs: [id],
    );
    return rows.single;
  }

  test('coordinator claims and persists a successful operation', () async {
    await insert(id: 'success', status: 'pending');
    final executor = _RecordingExecutor(SyncExecutionResult.success());

    await SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: executor,
      now: () => baseTime,
    ).run();

    expect(executor.operations.single.operationId, 'success');
    expect((await row('success'))['status'], 'synced');
  });

  test('permanent failure and conflict persist as blocked', () async {
    for (final entry in <String, SyncExecutionResult>{
      'permanent': SyncExecutionResult.permanentFailure(
        failureCode: SyncFailureCode.invalidData,
      ),
      'conflict': SyncExecutionResult.conflict(),
    }.entries) {
      await insert(id: entry.key, status: 'pending');
      await SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _RecordingExecutor(entry.value),
        now: () => baseTime,
      ).run();
      expect((await row(entry.key))['status'], 'blocked');
    }
  });

  test('future retry is not claimed before its due time', () async {
    final due = baseTime.add(const Duration(minutes: 1));
    await insert(
      id: 'future',
      status: 'pending',
      nextRetryAt: due.toIso8601String(),
    );
    final executor = _RecordingExecutor(SyncExecutionResult.success());
    final coordinator = SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: executor,
      now: () => baseTime,
    );

    await coordinator.run();
    expect(executor.operations, isEmpty);
    expect((await row('future'))['status'], 'pending');

    await SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: executor,
      now: () => due,
    ).run();
    expect(executor.operations.single.operationId, 'future');
    expect((await row('future'))['status'], 'synced');
  });

  test('claim rejects null and blank identities without changing the queue',
      () async {
    await insert(id: 'protected', status: 'pending');

    expect(
      await repository.claimNext(now: baseTime, sessionUserId: null),
      isNull,
    );
    expect(
      await repository.claimNext(now: baseTime, sessionUserId: '  '),
      isNull,
    );
    expect((await row('protected'))['status'], 'pending');
  });

  test('a user cannot claim another user operation, but its owner can',
      () async {
    await insert(
      id: 'user-a',
      status: 'pending',
      sessionUserId: 'user-a',
    );

    expect(
      await repository.claimNext(now: baseTime, sessionUserId: 'user-b'),
      isNull,
    );
    expect((await row('user-a'))['status'], 'pending');

    final claimed = await repository.claimNext(
      now: baseTime,
      sessionUserId: 'user-a',
    );
    expect(claimed?.operationId, 'user-a');
    expect((await row('user-a'))['status'], 'processing');
  });

  test('legacy queue rows remain pending and are not claimed', () async {
    for (final entry in <String, String>{
      'memorization': 'recorded_by',
      'attendance': 'recorded_by',
      'rating': 'rated_by',
    }.entries) {
      await insert(
        id: entry.key,
        status: 'pending',
        entityType: entry.key,
        payload: '{"${entry.value}":"user-1"}',
        sessionUserId: null,
      );
    }

    final executor = _RecordingExecutor(SyncExecutionResult.success());
    await SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: executor,
      now: () => baseTime,
    ).run();

    expect(executor.operations, isEmpty);
    for (final id in ['memorization', 'attendance', 'rating']) {
      expect((await row(id))['status'], 'pending');
    }
  });

  test('malformed and unsupported legacy operations remain pending', () async {
    final cases = <({
      String id,
      String entityType,
      String operationType,
      String payload,
      String code
    })>[
      (
        id: 'malformed',
        entityType: 'memorization',
        operationType: 'insert',
        payload: '{',
        code: 'invalidLegacyPayload',
      ),
      (
        id: 'non-map',
        entityType: 'memorization',
        operationType: 'insert',
        payload: '[]',
        code: 'invalidLegacyPayload',
      ),
      (
        id: 'missing-actor',
        entityType: 'memorization',
        operationType: 'insert',
        payload: '{}',
        code: 'missingIdentity',
      ),
      (
        id: 'blank-actor',
        entityType: 'attendance',
        operationType: 'insert',
        payload: '{"recorded_by":"  "}',
        code: 'missingIdentity',
      ),
      (
        id: 'wrong-actor-type',
        entityType: 'memorization',
        operationType: 'insert',
        payload: '{"recorded_by":123}',
        code: 'invalidLegacyPayload',
      ),
      (
        id: 'mismatch',
        entityType: 'rating',
        operationType: 'insert',
        payload: '{"rated_by":"user-2"}',
        code: 'identityMismatch',
      ),
      (
        id: 'legacy-update',
        entityType: 'attendance',
        operationType: 'update',
        payload: '{"recorded_by":"user-1"}',
        code: 'unsupportedLegacyUpdate',
      ),
      (
        id: 'unknown-entity',
        entityType: 'unknown',
        operationType: 'insert',
        payload: '{"recorded_by":"user-1"}',
        code: 'invalidLegacyPayload',
      ),
      (
        id: 'unknown-operation',
        entityType: 'memorization',
        operationType: 'delete',
        payload: '{"recorded_by":"user-1"}',
        code: 'invalidLegacyPayload',
      ),
    ];

    for (final item in cases) {
      await insert(
        id: item.id,
        status: 'pending',
        entityType: item.entityType,
        operationType: item.operationType,
        payload: item.payload,
        sessionUserId: null,
      );
    }

    await SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: _RecordingExecutor(SyncExecutionResult.success()),
      now: () => baseTime,
    ).run();

    for (final item in cases) {
      final persisted = await row(item.id);
      expect(persisted['status'], 'pending', reason: item.id);
      expect(persisted['failure_code'], isNull, reason: item.id);
    }
  });

  test('recovery restores stale processing while preserving queue metadata',
      () async {
    const payload = '{"id":"stale","keep":true}';
    await insert(
      id: 'stale',
      status: 'processing',
      payload: payload,
      retryCount: 2,
      startedAt: '2026-01-02T11:40:00.000Z',
      lastAttemptAt: '2026-01-02T11:45:00.000Z',
      lastError: 'previous failure',
    );
    expect(
      await repository.restoreStale(
        olderThan: baseTime.subtract(const Duration(minutes: 10)),
        sessionUserId: 'user-1',
      ),
      1,
    );
    final persisted = await row('stale');
    expect(persisted['status'], 'pending');
    expect(persisted['started_at'], isNull);
    expect(persisted['next_retry_at'], isNull);
    expect(persisted['payload'], payload);
    expect(persisted['retry_count'], 2);
    expect(persisted['last_error'], 'previous failure');
    expect(persisted['last_attempt_at'], '2026-01-02T11:45:00.000Z');
  });

  test('coordinator recovers stale processing before its first claim',
      () async {
    await insert(
      id: 'stale',
      status: 'processing',
      startedAt: '2026-01-02T11:40:00.000Z',
    );
    final executor = _RecordingExecutor(SyncExecutionResult.success());

    await SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: executor,
      now: () => baseTime,
    ).run();

    expect(executor.operations.single.operationId, 'stale');
    expect((await row('stale'))['status'], 'synced');
  });

  test('recent and boundary processing rows follow the strict cutoff',
      () async {
    await insert(
      id: 'old',
      status: 'processing',
      startedAt: '2026-01-02T11:49:59.999Z',
    );
    await insert(
      id: 'recent',
      status: 'processing',
      startedAt: '2026-01-02T11:51:00.000Z',
    );
    await insert(
      id: 'boundary',
      status: 'processing',
      startedAt: '2026-01-02T11:50:00.000Z',
    );

    final changed = await repository.restoreStale(
      olderThan: baseTime.subtract(const Duration(minutes: 10)),
      sessionUserId: 'user-1',
    );

    expect(changed, 1);
    expect((await row('recent'))['status'], 'processing');
    expect((await row('boundary'))['status'], 'processing');
    expect((await row('old'))['status'], 'pending');
  });

  test('recovery does not modify terminal states', () async {
    for (final status in ['synced', 'failed', 'blocked']) {
      await insert(
        id: status,
        status: status,
        retryCount: 3,
        lastError: 'keep',
        startedAt: '2026-01-02T10:00:00.000Z',
      );
    }

    expect(
      await repository.restoreStale(
        olderThan: baseTime.subtract(const Duration(minutes: 10)),
        sessionUserId: 'user-1',
      ),
      0,
    );
    for (final status in ['synced', 'failed', 'blocked']) {
      final persisted = await row(status);
      expect(persisted['status'], status);
      expect(persisted['retry_count'], 3);
      expect(persisted['last_error'], 'keep');
    }
  });

  test('scheduleRetry persists metadata and preserves payload', () async {
    const payload = '{"id":"retry","value":42}';
    await insert(
      id: 'retry',
      status: 'processing',
      payload: payload,
    );
    final lastAttempt = DateTime.utc(2026, 1, 2, 12, 1);
    final nextRetry = DateTime.utc(2026, 1, 2, 12, 2);

    expect(
      await repository.scheduleRetry(
        operationId: 'retry',
        sessionUserId: 'user-1',
        retryCount: 1,
        lastAttemptAt: lastAttempt,
        nextRetryAt: nextRetry,
        lastError: 'timeout',
        failureCode: 'transientNetworkError',
      ),
      1,
    );

    final persisted = await row('retry');
    expect(persisted['status'], 'pending');
    expect(persisted['retry_count'], 1);
    expect(persisted['last_attempt_at'], lastAttempt.toIso8601String());
    expect(persisted['next_retry_at'], nextRetry.toIso8601String());
    expect(persisted['last_error'], 'timeout');
    expect(persisted['failure_code'], 'transientNetworkError');
    expect(persisted['started_at'], isNull);
    expect(persisted['completed_at'], isNull);
    expect(persisted['payload'], payload);
  });

  test('runs five transient attempts with SQLite-persisted backoff', () async {
    const payload = '{"id":"five-attempts"}';
    await insert(id: 'five', status: 'pending', payload: payload);
    var clock = baseTime;
    final executor = _RecordingExecutor(
      SyncExecutionResult.transientFailure(
        failureCode: SyncFailureCode.transientNetworkError,
        safeMessage: 'temporary failure',
      ),
    );

    Future<void> runAt(DateTime time) async {
      clock = time;
      await SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: executor,
        now: () => clock,
      ).run();
    }

    await runAt(baseTime);
    expect(executor.operations, hasLength(1));
    var persisted = await row('five');
    expect(persisted['status'], 'pending');
    expect(persisted['retry_count'], 1);
    expect(persisted['next_retry_at'], '2026-01-02T12:00:30.000Z');
    expect(persisted['payload'], payload);

    await runAt(baseTime.add(const Duration(seconds: 29)));
    expect(executor.operations, hasLength(1));

    await runAt(baseTime.add(const Duration(seconds: 30)));
    persisted = await row('five');
    expect(executor.operations, hasLength(2));
    expect(persisted['retry_count'], 2);
    expect(persisted['next_retry_at'], '2026-01-02T12:01:30.000Z');

    await runAt(baseTime.add(const Duration(seconds: 90)));
    persisted = await row('five');
    expect(executor.operations, hasLength(3));
    expect(persisted['retry_count'], 3);
    expect(persisted['next_retry_at'], '2026-01-02T12:03:30.000Z');

    await runAt(baseTime.add(const Duration(seconds: 210)));
    persisted = await row('five');
    expect(executor.operations, hasLength(4));
    expect(persisted['retry_count'], 4);
    expect(persisted['next_retry_at'], '2026-01-02T12:07:30.000Z');

    await runAt(baseTime.add(const Duration(seconds: 450)));
    persisted = await row('five');
    expect(executor.operations, hasLength(5));
    expect(persisted['status'], 'failed');
    expect(persisted['retry_count'], 4);
    expect(persisted['last_error'], 'temporary failure');
    expect(persisted['failure_code'], 'transientNetworkError');
    expect(persisted['payload'], payload);

    await runAt(baseTime.add(const Duration(seconds: 900)));
    expect(executor.operations, hasLength(5));
  });
}

class _RecordingExecutor implements SyncOperationExecutor {
  _RecordingExecutor(this.result);

  final SyncExecutionResult result;
  final operations = <SyncQueueOperation>[];

  @override
  Future<SyncExecutionResult> execute(SyncQueueOperation operation) async {
    operations.add(operation);
    return result;
  }
}
