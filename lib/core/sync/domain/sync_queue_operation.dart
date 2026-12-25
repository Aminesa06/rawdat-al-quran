enum SyncQueueStatus {
  pending,
  processing,
  synced,
  failed,
  blocked;

  String get dbValue => name;

  static SyncQueueStatus fromDbValue(Object? value) {
    final raw = value?.toString();
    for (final status in values) {
      if (status.dbValue == raw) return status;
    }
    throw FormatException('Unknown sync queue status: $raw');
  }
}

class SyncQueueOperation {
  const SyncQueueOperation({
    required this.operationId,
    required this.entityType,
    required this.entityId,
    required this.operationType,
    required this.payload,
    required this.recordedAtDevice,
    required this.status,
    required this.retryCount,
    required this.lastError,
    required this.createdAt,
    this.sessionUserId,
    this.startedAt,
    this.nextRetryAt,
    this.lastAttemptAt,
    this.completedAt,
    this.failureCode,
    this.payloadVersion = 1,
  });

  final String operationId;
  final String entityType;
  final String entityId;
  final String operationType;
  final String payload;
  final DateTime recordedAtDevice;
  final SyncQueueStatus status;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  final String? sessionUserId;
  final DateTime? startedAt;
  final DateTime? nextRetryAt;
  final DateTime? lastAttemptAt;
  final DateTime? completedAt;
  final String? failureCode;
  final int payloadVersion;

  bool get isLegacy => sessionUserId == null && payloadVersion == 1;

  factory SyncQueueOperation.fromMap(Map<String, Object?> map) {
    String requiredString(String key) {
      final value = map[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Missing or invalid $key in sync queue operation');
      }
      return value;
    }

    int parseInt(String key, {required int fallback}) {
      final value = map[key];
      if (value == null) return fallback;
      if (value is int) return value;
      if (value is num && value == value.toInt()) return value.toInt();
      if (value is String) {
        final parsed = int.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw FormatException('Invalid $key in sync queue operation');
    }

    DateTime parseRequiredDate(String key) {
      final parsed = DateTime.tryParse(requiredString(key));
      if (parsed == null) {
        throw FormatException('Invalid $key in sync queue operation');
      }
      return parsed;
    }

    DateTime? parseOptionalDate(String key) {
      final value = map[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Invalid $key in sync queue operation');
      }
      final parsed = DateTime.tryParse(value);
      if (parsed == null) {
        throw FormatException('Invalid $key in sync queue operation');
      }
      return parsed;
    }

    final retryCount = parseInt('retry_count', fallback: 0);
    if (retryCount < 0) {
      throw const FormatException('retry_count cannot be negative');
    }

    return SyncQueueOperation(
      operationId: requiredString('operation_id'),
      entityType: requiredString('entity_type'),
      entityId: requiredString('entity_id'),
      operationType: requiredString('operation_type'),
      payload: requiredString('payload'),
      recordedAtDevice: parseRequiredDate('recorded_at_device'),
      status: SyncQueueStatus.fromDbValue(map['status'] ?? 'pending'),
      retryCount: retryCount,
      lastError: map['last_error'] as String?,
      createdAt: parseRequiredDate('created_at'),
      sessionUserId: map['session_user_id'] as String?,
      startedAt: parseOptionalDate('started_at'),
      nextRetryAt: parseOptionalDate('next_retry_at'),
      lastAttemptAt: parseOptionalDate('last_attempt_at'),
      completedAt: parseOptionalDate('completed_at'),
      failureCode: map['failure_code'] as String?,
      payloadVersion: parseInt('payload_version', fallback: 1),
    );
  }

  Map<String, Object?> toMap() => {
        'operation_id': operationId,
        'entity_type': entityType,
        'entity_id': entityId,
        'operation_type': operationType,
        'payload': payload,
        'recorded_at_device': recordedAtDevice.toIso8601String(),
        'status': status.dbValue,
        'retry_count': retryCount,
        'last_error': lastError,
        'created_at': createdAt.toIso8601String(),
        'session_user_id': sessionUserId,
        'started_at': startedAt?.toIso8601String(),
        'next_retry_at': nextRetryAt?.toIso8601String(),
        'last_attempt_at': lastAttemptAt?.toIso8601String(),
        'completed_at': completedAt?.toIso8601String(),
        'failure_code': failureCode,
        'payload_version': payloadVersion,
      };
}
