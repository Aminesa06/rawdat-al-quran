import 'sync_execution_result.dart';
import 'sync_queue_operation.dart';

abstract interface class SyncOperationExecutor {
  Future<SyncExecutionResult> execute(SyncQueueOperation operation);
}
