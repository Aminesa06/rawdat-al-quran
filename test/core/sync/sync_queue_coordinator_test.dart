import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_queue_coordinator.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_queue_providers.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_execution_result.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_failure_code.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_operation_executor.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_operation.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_repository.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';

const _testIdentity = SyncIdentity('user-1', canSyncRemotely: true);

void main() {
  final now = DateTime.utc(2026, 1, 2, 12);

  test('processes operations sequentially and marks success', () async {
    final repository = _FakeRepository([_operation('one'), _operation('two')]);
    final executor = _RecordingExecutor();
    final coordinator = SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: executor,
      now: () => now,
    );

    await coordinator.run();

    expect(executor.ids, ['one', 'two']);
    expect(repository.synced, ['one', 'two']);
    expect(executor.maxConcurrent, 1);
  });

  test('coalesces run requests and stop prevents a new claim', () async {
    final repository = _FakeRepository([_operation('one'), _operation('two')]);
    final executorStarted = Completer<void>();
    final gate = _RecordingExecutor(
      blockFirst: true,
      started: executorStarted,
    );
    final coordinator = SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: gate,
      now: () => now,
    );

    final first = coordinator.run();
    final second = coordinator.run();
    await executorStarted.future;
    coordinator.stop();
    gate.release();
    await Future.wait([first, second]);

    expect(repository.claimed, ['one']);
  });

  test('schedules transient retry with the defined backoff', () async {
    final repository = _FakeRepository([_operation('one')]);
    final coordinator = SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: _FixedExecutor(
        SyncExecutionResult.transientFailure(
          failureCode: SyncFailureCode.transientNetworkError,
          safeMessage: 'offline',
        ),
      ),
      now: () => now,
    );

    await coordinator.run();

    expect(repository.retryCount, 1);
    expect(repository.nextRetryAt, now.add(const Duration(seconds: 30)));
  });

  test('uses 30, 60, 120, and 240 second backoffs', () async {
    const expected = [30, 60, 120, 240];
    for (var index = 0; index < expected.length; index++) {
      final repository = _FakeRepository([
        _operation('one', retryCount: index),
      ]);
      await SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(
          SyncExecutionResult.transientFailure(
            failureCode: SyncFailureCode.transientNetworkError,
          ),
        ),
        now: () => now,
      ).run();

      expect(
        repository.nextRetryAt,
        now.add(Duration(seconds: expected[index])),
      );
    }
  });

  test('routes permanent failure and conflict to blocked', () async {
    for (final result in [
      SyncExecutionResult.permanentFailure(
        failureCode: SyncFailureCode.invalidData,
      ),
      SyncExecutionResult.conflict(),
    ]) {
      final repository = _FakeRepository([_operation('one')]);
      await SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(result),
        now: () => now,
      ).run();
      expect(repository.blocked, ['one']);
    }
  });

  test('fifth execution becomes failed instead of being rescheduled', () async {
    final repository = _FakeRepository([_operation('one', retryCount: 4)]);
    await SyncQueueCoordinator(
      identity: _testIdentity,
      repository: repository,
      executor: _FixedExecutor(
        SyncExecutionResult.transientFailure(
          failureCode: SyncFailureCode.transientNetworkError,
        ),
      ),
      now: () => now,
    ).run();

    expect(repository.failed, ['one']);
    expect(repository.retryCount, isNull);
  });

  test('coordinator provider uses overridden repository and executor',
      () async {
    final repository = _FakeRepository([_operation('one')]);
    final executor = _FixedExecutor(SyncExecutionResult.success());
    final container = ProviderContainer(
      overrides: [
        syncQueueRepositoryProvider.overrideWithValue(repository),
        syncOperationExecutorProvider.overrideWithValue(executor),
        syncIdentityProvider.overrideWithValue(_testIdentity),
      ],
    );
    addTearDown(container.dispose);

    final coordinator = container.read(syncQueueCoordinatorProvider);
    await coordinator.run();
    expect(repository.synced, ['one']);
  });

  test('propagates repository errors without reclassifying them', () async {
    final repository = _FakeRepository(
      [_operation('one')],
      throwOnMarkSynced: true,
    );

    await expectLater(
      SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(SyncExecutionResult.success()),
        now: () => now,
      ).run(),
      throwsA(isA<StateError>()),
    );
    expect(repository.claimed, ['one']);
  });

  test('propagates restoreStale errors before claiming', () async {
    final error = StateError('restore failed');
    final repository = _FakeRepository(
      [_operation('one')],
      restoreError: error,
    );

    await expectLater(
      SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(SyncExecutionResult.success()),
        now: () => now,
      ).run(),
      throwsA(same(error)),
    );
    expect(repository.claimed, isEmpty);
  });

  test('propagates claimNext errors without executing', () async {
    final error = StateError('claim failed');
    final repository = _FakeRepository(
      [_operation('one')],
      claimError: error,
    );
    final executor = _RecordingExecutor();

    await expectLater(
      SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: executor,
        now: () => now,
      ).run(),
      throwsA(same(error)),
    );
    expect(executor.ids, isEmpty);
  });

  test('propagates markFailed errors', () async {
    final error = StateError('mark failed error');
    final repository = _FakeRepository(
      [_operation('one', retryCount: 4)],
      markFailedError: error,
    );

    await expectLater(
      SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(
          SyncExecutionResult.transientFailure(
            failureCode: SyncFailureCode.transientNetworkError,
          ),
        ),
        now: () => now,
      ).run(),
      throwsA(same(error)),
    );
  });

  test('propagates markBlocked errors', () async {
    final error = StateError('mark blocked error');
    final repository = _FakeRepository(
      [_operation('one')],
      markBlockedError: error,
    );

    await expectLater(
      SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(
          SyncExecutionResult.permanentFailure(
            failureCode: SyncFailureCode.invalidData,
          ),
        ),
        now: () => now,
      ).run(),
      throwsA(same(error)),
    );
  });

  test('propagates scheduleRetry errors', () async {
    final error = StateError('schedule failed');
    final repository = _FakeRepository(
      [_operation('one')],
      scheduleRetryError: error,
    );

    await expectLater(
      SyncQueueCoordinator(
        identity: _testIdentity,
        repository: repository,
        executor: _FixedExecutor(
          SyncExecutionResult.transientFailure(
            failureCode: SyncFailureCode.transientNetworkError,
          ),
        ),
        now: () => now,
      ).run(),
      throwsA(same(error)),
    );
  });
}

SyncQueueOperation _operation(String id, {int retryCount = 0}) {
  return SyncQueueOperation(
    operationId: id,
    entityType: 'memorization',
    entityId: id,
    operationType: 'insert',
    payload: '{"recorded_by":"user-1"}',
    recordedAtDevice: DateTime.utc(2026, 1, 2),
    status: SyncQueueStatus.pending,
    retryCount: retryCount,
    lastError: null,
    createdAt: DateTime.utc(2026, 1, 2),
    sessionUserId: 'user-1',
  );
}

class _FixedExecutor implements SyncOperationExecutor {
  const _FixedExecutor(this.result);
  final SyncExecutionResult result;

  @override
  Future<SyncExecutionResult> execute(SyncQueueOperation operation) async =>
      result;
}

class _RecordingExecutor implements SyncOperationExecutor {
  _RecordingExecutor({this.blockFirst = false, this.started});
  final bool blockFirst;
  final Completer<void>? started;
  final ids = <String>[];
  int active = 0;
  int maxConcurrent = 0;
  Completer<void>? gate;

  @override
  Future<SyncExecutionResult> execute(SyncQueueOperation operation) async {
    ids.add(operation.operationId);
    if (!(started?.isCompleted ?? true)) {
      started!.complete();
    }
    active++;
    if (active > maxConcurrent) maxConcurrent = active;
    if (blockFirst && operation.operationId == 'one') {
      gate ??= Completer<void>();
      await gate!.future;
    }
    active--;
    return SyncExecutionResult.success();
  }

  void release() => gate?.complete();
}

class _FakeRepository implements SyncQueueRepository {
  _FakeRepository(
    Iterable<SyncQueueOperation> operations, {
    this.throwOnMarkSynced = false,
    this.restoreError,
    this.claimError,
    this.markFailedError,
    this.markBlockedError,
    this.scheduleRetryError,
  }) : pending = operations.toList();

  final List<SyncQueueOperation> pending;
  final bool throwOnMarkSynced;
  final Object? restoreError;
  final Object? claimError;
  final Object? markFailedError;
  final Object? markBlockedError;
  final Object? scheduleRetryError;
  final claimed = <String>[];
  final synced = <String>[];
  final blocked = <String>[];
  final failed = <String>[];
  int? retryCount;
  DateTime? nextRetryAt;

  @override
  Future<List<SyncQueueOperation>> readReady(
          {required DateTime now, String? sessionUserId, int? limit}) async =>
      pending;

  @override
  Future<SyncQueueOperation?> claimNext({
    required DateTime now,
    String? sessionUserId,
  }) async {
    if (claimError != null) throw claimError!;
    if (pending.isEmpty) return null;
    final operation = pending.removeAt(0);
    claimed.add(operation.operationId);
    return operation.copyWithForTest(status: SyncQueueStatus.processing);
  }

  @override
  Future<int> restoreStale(
      {required DateTime olderThan, String? sessionUserId}) async {
    if (restoreError != null) throw restoreError!;
    return 0;
  }

  @override
  Future<int> retryFailed(
          {required String operationId, required String sessionUserId}) async =>
      0;

  @override
  Future<int> retryBlocked(
          {required String operationId, required String sessionUserId}) async =>
      0;

  @override
  Future<int> updateAttempt(
          {required String operationId,
          required String sessionUserId,
          required int retryCount,
          required DateTime lastAttemptAt,
          DateTime? nextRetryAt,
          String? lastError,
          String? failureCode}) async =>
      1;

  @override
  Future<int> scheduleRetry(
      {required String operationId,
      required String sessionUserId,
      required int retryCount,
      required DateTime lastAttemptAt,
      required DateTime nextRetryAt,
      String? lastError,
      String? failureCode}) async {
    if (scheduleRetryError != null) throw scheduleRetryError!;
    this.retryCount = retryCount;
    this.nextRetryAt = nextRetryAt;
    return 1;
  }

  @override
  Future<int> markSynced(
      {required String operationId,
      required String sessionUserId,
      DateTime? completedAt}) async {
    if (throwOnMarkSynced) throw StateError('storage failure');
    synced.add(operationId);
    return 1;
  }

  @override
  Future<int> markFailed(
      {required String operationId,
      required String sessionUserId,
      String? lastError,
      String? failureCode,
      DateTime? completedAt}) async {
    if (markFailedError != null) throw markFailedError!;
    failed.add(operationId);
    return 1;
  }

  @override
  Future<int> markBlocked(
      {required String operationId,
      required String sessionUserId,
      String? lastError,
      String? failureCode,
      DateTime? completedAt}) async {
    if (markBlockedError != null) throw markBlockedError!;
    blocked.add(operationId);
    return 1;
  }

  @override
  Future<int> deleteSynced(
          {required String operationId, required String sessionUserId}) async =>
      1;
}

extension on SyncQueueOperation {
  SyncQueueOperation copyWithForTest({SyncQueueStatus? status}) =>
      SyncQueueOperation(
        operationId: operationId,
        entityType: entityType,
        entityId: entityId,
        operationType: operationType,
        payload: payload,
        recordedAtDevice: recordedAtDevice,
        status: status ?? this.status,
        retryCount: retryCount,
        lastError: lastError,
        createdAt: createdAt,
        sessionUserId: sessionUserId,
        startedAt: startedAt,
        nextRetryAt: nextRetryAt,
        lastAttemptAt: lastAttemptAt,
        completedAt: completedAt,
        failureCode: failureCode,
        payloadVersion: payloadVersion,
      );
}
