import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_queue_providers.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_execution_result.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_failure_code.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_operation_executor.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_operation.dart';

class _FakeExecutor implements SyncOperationExecutor {
  const _FakeExecutor(this.result);

  final SyncExecutionResult result;

  @override
  Future<SyncExecutionResult> execute(SyncQueueOperation operation) async {
    return result;
  }
}

void main() {
  test('identity exposes authentication state without Supabase types', () {
    const authenticated = SyncIdentity('user-1');
    const anonymous = SyncIdentity(null);
    const empty = SyncIdentity('');
    const whitespace = SyncIdentity('  ');

    expect(authenticated.currentUserId, 'user-1');
    expect(authenticated.isAuthenticated, isTrue);
    expect(anonymous.currentUserId, isNull);
    expect(anonymous.isAuthenticated, isFalse);
    expect(empty.isAuthenticated, isFalse);
    expect(whitespace.isAuthenticated, isFalse);
  });

  test('identity permits remote sync only for an explicit online identity', () {
    const online = SyncIdentity('user-1', canSyncRemotely: true);
    const offline = SyncIdentity('user-1');
    const mismatched = SyncIdentity('user-1', canSyncRemotely: false);
    const anonymous = SyncIdentity(null, canSyncRemotely: true);

    expect(online.canSyncRemotely, isTrue);
    expect(offline.canSyncRemotely, isFalse);
    expect(mismatched.canSyncRemotely, isFalse);
    expect(anonymous.canSyncRemotely, isFalse);
  });

  test('execution results distinguish supported outcomes', () {
    final success = SyncExecutionResult.success();
    final transient = SyncExecutionResult.transientFailure(
      failureCode: SyncFailureCode.transientNetworkError,
      safeMessage: 'temporary',
    );
    final permanent = SyncExecutionResult.permanentFailure(
      failureCode: SyncFailureCode.permissionDenied,
      safeMessage: 'denied',
    );
    final conflict = SyncExecutionResult.conflict(
      safeMessage: 'conflict',
    );

    expect(success.isSuccess, isTrue);
    expect(success.failureCode, isNull);
    expect(transient.isTransientFailure, isTrue);
    expect(transient.failureCode, SyncFailureCode.transientNetworkError);
    expect(permanent.isPermanentFailure, isTrue);
    expect(permanent.failureCode, SyncFailureCode.permissionDenied);
    expect(conflict.isConflict, isTrue);
    expect(conflict.failureCode, SyncFailureCode.conflict);
    expect(conflict.safeMessage, 'conflict');
  });

  test('rejects incompatible failure codes', () {
    expect(
      () => SyncExecutionResult.transientFailure(
        failureCode: SyncFailureCode.permissionDenied,
      ),
      throwsArgumentError,
    );
    expect(
      () => SyncExecutionResult.permanentFailure(
        failureCode: SyncFailureCode.transientNetworkError,
      ),
      throwsArgumentError,
    );
    expect(
      () => SyncExecutionResult.transientFailure(
        failureCode: SyncFailureCode.conflict,
      ),
      throwsArgumentError,
    );
  });

  test('server and unknown errors can follow execution context', () {
    final serverTransient = SyncExecutionResult.transientFailure(
      failureCode: SyncFailureCode.serverError,
    );
    final serverPermanent = SyncExecutionResult.permanentFailure(
      failureCode: SyncFailureCode.serverError,
    );
    final unknownTransient = SyncExecutionResult.transientFailure(
      failureCode: SyncFailureCode.unknownError,
    );
    final unknownPermanent = SyncExecutionResult.permanentFailure(
      failureCode: SyncFailureCode.unknownError,
    );

    expect(serverTransient.isTransientFailure, isTrue);
    expect(serverPermanent.isPermanentFailure, isTrue);
    expect(unknownTransient.isTransientFailure, isTrue);
    expect(unknownPermanent.isPermanentFailure, isTrue);
  });

  test('safeMessage does not determine execution status', () {
    final result = SyncExecutionResult.transientFailure(
      failureCode: SyncFailureCode.transientNetworkError,
      safeMessage: 'this message does not classify the result',
    );

    expect(result.status, SyncExecutionStatus.transientFailure);
    expect(result.safeMessage, isNotEmpty);
  });

  test('failure codes contain the agreed categories', () {
    expect(
      SyncFailureCode.values,
      containsAll(<SyncFailureCode>[
        SyncFailureCode.missingIdentity,
        SyncFailureCode.identityMismatch,
        SyncFailureCode.invalidLegacyPayload,
        SyncFailureCode.unsupportedLegacyUpdate,
        SyncFailureCode.transientNetworkError,
        SyncFailureCode.serverError,
        SyncFailureCode.permissionDenied,
        SyncFailureCode.invalidData,
        SyncFailureCode.conflict,
        SyncFailureCode.unknownError,
      ]),
    );
  });

  test('Riverpod contracts can be overridden independently', () {
    const identity = SyncIdentity('user-1');
    final result = SyncExecutionResult.success();
    final executor = _FakeExecutor(result);
    final container = ProviderContainer(
      overrides: [
        syncIdentityProvider.overrideWithValue(identity),
        syncOperationExecutorProvider.overrideWithValue(executor),
      ],
    );
    addTearDown(container.dispose);

    expect(identical(container.read(syncIdentityProvider), identity), isTrue);
    expect(
      identical(container.read(syncOperationExecutorProvider), executor),
      isTrue,
    );
  });
}
