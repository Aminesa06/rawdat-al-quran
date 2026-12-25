enum AttendanceStatus {
  present('present', 'حاضر'),
  absent('absent', 'غائب');

  const AttendanceStatus(this.dbValue, this.labelAr);
  final String dbValue;
  final String labelAr;

  static AttendanceStatus fromDb(String value) {
    return AttendanceStatus.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => AttendanceStatus.absent,
    );
  }
}

enum AttendanceSource {
  manual('manual', 'يدوي'),
  qr('qr', 'رمز QR');

  const AttendanceSource(this.dbValue, this.labelAr);
  final String dbValue;
  final String labelAr;

  static AttendanceSource fromDb(String value) {
    return AttendanceSource.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => AttendanceSource.manual,
    );
  }
}

class AttendanceRecord {
  const AttendanceRecord({
    required this.id,
    required this.sessionId,
    required this.studentId,
    required this.status,
    required this.source,
    this.absenceNote,
    required this.recordedBy,
    required this.recordedAtDevice,
    this.syncedAtServer,
    this.isLateEntry = false,
    this.updatedBy,
    this.updatedAt,
    this.syncStatus = 'synced',
    this.isFromCache = false,
  });

  final String id;
  final String sessionId;
  final String studentId;
  final AttendanceStatus status;
  final AttendanceSource source;
  final String? absenceNote;
  final String recordedBy;
  final DateTime recordedAtDevice;
  final DateTime? syncedAtServer;
  final bool isLateEntry;
  final String? updatedBy;
  final DateTime? updatedAt;
  final String syncStatus;
  final bool isFromCache;

  factory AttendanceRecord.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return AttendanceRecord(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      studentId: json['student_id'] as String,
      status: AttendanceStatus.fromDb(json['status'] as String),
      source: AttendanceSource.fromDb(
        json['source'] as String? ?? AttendanceSource.manual.dbValue,
      ),
      absenceNote: json['absence_note'] as String?,
      recordedBy: json['recorded_by'] as String,
      recordedAtDevice: DateTime.parse(json['recorded_at_device'] as String),
      syncedAtServer: json['synced_at_server'] != null
          ? DateTime.parse(json['synced_at_server'] as String)
          : null,
      isLateEntry: json['is_late_entry'] as bool? ?? false,
      updatedBy: json['updated_by'] as String?,
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : null,
      syncStatus: 'synced',
      isFromCache: isFromCache,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'session_id': sessionId,
      'student_id': studentId,
      'status': status.dbValue,
      'source': source.dbValue,
      'absence_note': absenceNote,
      'recorded_by': recordedBy,
      'recorded_at_device': recordedAtDevice.toIso8601String(),
      'is_late_entry': isLateEntry,
      if (updatedBy != null) 'updated_by': updatedBy,
    };
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'session_id': sessionId,
      'student_id': studentId,
      'status': status.dbValue,
      'source': source.dbValue,
      'absence_note': absenceNote,
      'recorded_by': recordedBy,
      'recorded_at_device': recordedAtDevice.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory AttendanceRecord.fromSqliteMap(Map<String, dynamic> map) {
    return AttendanceRecord(
      id: map['id'] as String,
      sessionId: map['session_id'] as String,
      studentId: map['student_id'] as String,
      status: AttendanceStatus.fromDb(map['status'] as String),
      source: AttendanceSource.fromDb(
        map['source'] as String? ?? AttendanceSource.manual.dbValue,
      ),
      absenceNote: map['absence_note'] as String?,
      recordedBy: map['recorded_by'] as String,
      recordedAtDevice: DateTime.parse(map['recorded_at_device'] as String),
      syncStatus: map['sync_status'] as String? ?? 'pending',
      isFromCache: true,
    );
  }
}
