import 'sync_failure_code.dart';

enum SyncExecutionStatus {
  success,
  transientFailure,
  permanentFailure,
  conflict,
}

class SyncExecutionResult {
  const SyncExecutionResult._({
    required this.status,
    this.failureCode,
    this.safeMessage,
  });

  SyncExecutionResult.success()
      : this._(status: SyncExecutionStatus.success);

  factory SyncExecutionResult.transientFailure({
    required SyncFailureCode failureCode,
    String? safeMessage,
  }) {
    _validateFailureCode(
      SyncExecutionStatus.transientFailure,
      failureCode,
    );
    return SyncExecutionResult._(
      status: SyncExecutionStatus.transientFailure,
      failureCode: failureCode,
      safeMessage: safeMessage,
    );
  }

  factory SyncExecutionResult.permanentFailure({
    required SyncFailureCode failureCode,
    String? safeMessage,
  }) {
    _validateFailureCode(
      SyncExecutionStatus.permanentFailure,
      failureCode,
    );
    return SyncExecutionResult._(
      status: SyncExecutionStatus.permanentFailure,
      failureCode: failureCode,
      safeMessage: safeMessage,
    );
  }

  factory SyncExecutionResult.conflict({
    String? safeMessage,
  }) {
    return SyncExecutionResult._(
      status: SyncExecutionStatus.conflict,
      failureCode: SyncFailureCode.conflict,
      safeMessage: safeMessage,
    );
  }

  final SyncExecutionStatus status;
  final SyncFailureCode? failureCode;
  final String? safeMessage;

  bool get isSuccess => status == SyncExecutionStatus.success;
  bool get isTransientFailure =>
      status == SyncExecutionStatus.transientFailure;
  bool get isPermanentFailure =>
      status == SyncExecutionStatus.permanentFailure;
  bool get isConflict => status == SyncExecutionStatus.conflict;

  static void _validateFailureCode(
    SyncExecutionStatus status,
    SyncFailureCode code,
  ) {
    final isValid = switch (code) {
      SyncFailureCode.transientNetworkError =>
        status == SyncExecutionStatus.transientFailure,
      SyncFailureCode.permissionDenied ||
      SyncFailureCode.invalidData ||
      SyncFailureCode.identityMismatch ||
      SyncFailureCode.missingIdentity ||
      SyncFailureCode.invalidLegacyPayload ||
      SyncFailureCode.unsupportedLegacyUpdate =>
        status == SyncExecutionStatus.permanentFailure,
      SyncFailureCode.conflict => status == SyncExecutionStatus.conflict,
      SyncFailureCode.serverError || SyncFailureCode.unknownError =>
        status == SyncExecutionStatus.transientFailure ||
            status == SyncExecutionStatus.permanentFailure,
    };

    if (!isValid) {
      throw ArgumentError.value(
        code,
        'failureCode',
        'Failure code is incompatible with execution status',
      );
    }
  }
}
