import 'dart:async';
import 'dart:convert';

import '../domain/sync_execution_result.dart';
import '../domain/sync_failure_code.dart';
import '../domain/sync_operation_executor.dart';
import '../domain/sync_queue_operation.dart';
import '../domain/sync_queue_repository.dart';
import '../domain/sync_identity.dart';

class SyncQueueCoordinator {
  SyncQueueCoordinator({
    required SyncQueueRepository repository,
    required SyncOperationExecutor executor,
    required SyncIdentity identity,
    DateTime Function()? now,
  })  : _repository = repository,
        _executor = executor,
        _identity = identity,
        _now = now ?? DateTime.now;

  static const _maxAttempts = 5;
  static const _staleAfter = Duration(minutes: 10);
  static const _backoff = <Duration>[
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 4),
  ];

  final SyncQueueRepository _repository;
  final SyncOperationExecutor _executor;
  final SyncIdentity _identity;
  final DateTime Function() _now;
  Future<void>? _runFuture;
  bool _stopRequested = false;
  bool _runRequested = false;

  Future<void> run() {
    _runRequested = true;
    _stopRequested = false;
    final running = _runFuture;
    if (running != null) return running;
    final completer = Completer<void>();
    _runFuture = completer.future;
    unawaited(_runAndComplete(completer));
    return completer.future;
  }

  void stop() {
    _stopRequested = true;
    _runRequested = false;
  }

  Future<void> _runLoop() async {
    if (!_identity.canSyncRemotely) return;
    while (_runRequested && !_stopRequested) {
      _runRequested = false;
      final now = _now().toUtc();
      await _repository.restoreStale(
        olderThan: now.subtract(_staleAfter),
        sessionUserId: _identity.currentUserId,
      );

      while (!_stopRequested) {
        final operation = await _repository.claimNext(
          now: _now().toUtc(),
          sessionUserId: _identity.currentUserId,
        );
        if (operation == null) break;
        final identityFailureCode = _identityFailureCode(operation);
        if (identityFailureCode != null) {
          _requireSingle(
              await _repository.markBlocked(
                operationId: operation.operationId,
                sessionUserId: _identity.currentUserId!,
                failureCode: identityFailureCode,
                lastError: 'Queue operation identity could not be verified',
                completedAt: _now().toUtc(),
              ),
              'markBlocked');
          continue;
        }
        await _process(operation);
      }
    }
  }

  String? _identityFailureCode(SyncQueueOperation operation) {
    final identity = _identity;
    final currentUserId = identity.currentUserId;
    if (!identity.canSyncRemotely || currentUserId?.trim().isNotEmpty != true) {
      return SyncFailureCode.missingIdentity.name;
    }

    const knownEntityTypes = <String>{
      'memorization',
      'rating',
      'attendance',
    };
    const knownOperationTypes = <String>{'insert', 'update'};
    if (!knownEntityTypes.contains(operation.entityType) ||
        !knownOperationTypes.contains(operation.operationType)) {
      return operation.isLegacy
          ? SyncFailureCode.invalidLegacyPayload.name
          : SyncFailureCode.invalidData.name;
    }

    if (!operation.isLegacy) {
      return operation.sessionUserId == currentUserId
          ? null
          : SyncFailureCode.identityMismatch.name;
    }

    if (operation.operationType == 'update') {
      return SyncFailureCode.unsupportedLegacyUpdate.name;
    }

    final actorField = switch (operation.entityType) {
      'rating' => 'rated_by',
      'memorization' || 'attendance' => 'recorded_by',
      _ => null,
    };
    if (actorField == null) {
      return SyncFailureCode.invalidLegacyPayload.name;
    }

    try {
      final payload = jsonDecode(operation.payload);
      if (payload is! Map<String, dynamic>) {
        return SyncFailureCode.invalidLegacyPayload.name;
      }
      final actor = payload[actorField];
      if (actor == null || (actor is String && actor.trim().isEmpty)) {
        return SyncFailureCode.missingIdentity.name;
      }
      if (actor is! String) {
        return SyncFailureCode.invalidLegacyPayload.name;
      }
      return actor == currentUserId
          ? null
          : SyncFailureCode.identityMismatch.name;
    } catch (_) {
      return SyncFailureCode.invalidLegacyPayload.name;
    }
  }

  Future<void> _runAndComplete(Completer<void> completer) async {
    try {
      await _runLoop();
      completer.complete();
    } catch (error, stackTrace) {
      completer.completeError(error, stackTrace);
    } finally {
      if (identical(_runFuture, completer.future)) _runFuture = null;
      if (_runRequested && !_stopRequested) {
        run();
      }
    }
  }

  Future<void> _process(SyncQueueOperation operation) async {
    final result = await _executor.execute(operation);
    switch (result.status) {
      case SyncExecutionStatus.success:
        _requireSingle(
            await _repository.markSynced(
              operationId: operation.operationId,
              sessionUserId: _identity.currentUserId!,
              completedAt: _now().toUtc(),
            ),
            'markSynced');
      case SyncExecutionStatus.permanentFailure:
        _requireSingle(
            await _repository.markBlocked(
              operationId: operation.operationId,
              sessionUserId: _identity.currentUserId!,
              lastError: result.safeMessage,
              failureCode: result.failureCode?.name,
              completedAt: _now().toUtc(),
            ),
            'markBlocked');
      case SyncExecutionStatus.conflict:
        _requireSingle(
            await _repository.markBlocked(
              operationId: operation.operationId,
              sessionUserId: _identity.currentUserId!,
              lastError: result.safeMessage,
              failureCode: SyncFailureCode.conflict.name,
              completedAt: _now().toUtc(),
            ),
            'markBlocked');
      case SyncExecutionStatus.transientFailure:
        final retryCount = operation.retryCount + 1;
        if (retryCount >= _maxAttempts) {
          _requireSingle(
              await _repository.markFailed(
                operationId: operation.operationId,
                sessionUserId: _identity.currentUserId!,
                lastError: result.safeMessage,
                failureCode: result.failureCode?.name,
                completedAt: _now().toUtc(),
              ),
              'markFailed');
        } else {
          final attemptedAt = _now().toUtc();
          _requireSingle(
              await _repository.scheduleRetry(
                operationId: operation.operationId,
                sessionUserId: _identity.currentUserId!,
                retryCount: retryCount,
                lastAttemptAt: attemptedAt,
                nextRetryAt: attemptedAt.add(_backoff[retryCount - 1]),
                lastError: result.safeMessage,
                failureCode: result.failureCode?.name,
              ),
              'scheduleRetry');
        }
    }
  }

  void _requireSingle(int changed, String operation) {
    if (changed != 1) {
      throw StateError('$operation affected $changed queue rows');
    }
  }
}
