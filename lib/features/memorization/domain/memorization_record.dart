class MemorizationRecord {
  const MemorizationRecord({
    required this.id,
    required this.sessionId,
    required this.studentId,
    required this.surahNumber,
    required this.ayahFrom,
    required this.ayahTo,
    required this.pageNumber,
    required this.recordedBy,
    required this.recordedAtDevice,
    this.syncedAtServer,
    this.isLateEntry = false,
    this.createdAt,
    this.syncStatus = 'synced',
    this.isFromCache = false,
  });

  final String id;
  final String sessionId;
  final String studentId;
  final int surahNumber;
  final int ayahFrom;
  final int ayahTo;
  final int pageNumber;
  final String recordedBy;
  final DateTime recordedAtDevice;
  final DateTime? syncedAtServer;
  final bool isLateEntry;
  final DateTime? createdAt;
  final String syncStatus;
  final bool isFromCache;

  factory MemorizationRecord.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return MemorizationRecord(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      studentId: json['student_id'] as String,
      surahNumber: json['surah_number'] as int,
      ayahFrom: json['ayah_from'] as int,
      ayahTo: json['ayah_to'] as int,
      pageNumber: json['page_number'] as int,
      recordedBy: json['recorded_by'] as String,
      recordedAtDevice: DateTime.parse(json['recorded_at_device'] as String),
      syncedAtServer: json['synced_at_server'] != null
          ? DateTime.parse(json['synced_at_server'] as String)
          : null,
      isLateEntry: json['is_late_entry'] as bool? ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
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
      'surah_number': surahNumber,
      'ayah_from': ayahFrom,
      'ayah_to': ayahTo,
      'page_number': pageNumber,
      'recorded_by': recordedBy,
      'recorded_at_device': recordedAtDevice.toIso8601String(),
      'is_late_entry': isLateEntry,
    };
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'session_id': sessionId,
      'student_id': studentId,
      'surah_number': surahNumber,
      'ayah_from': ayahFrom,
      'ayah_to': ayahTo,
      'page_number': pageNumber,
      'recorded_by': recordedBy,
      'recorded_at_device': recordedAtDevice.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory MemorizationRecord.fromSqliteMap(Map<String, dynamic> map) {
    return MemorizationRecord(
      id: map['id'] as String,
      sessionId: map['session_id'] as String,
      studentId: map['student_id'] as String,
      surahNumber: map['surah_number'] as int,
      ayahFrom: map['ayah_from'] as int,
      ayahTo: map['ayah_to'] as int,
      pageNumber: map['page_number'] as int,
      recordedBy: map['recorded_by'] as String,
      recordedAtDevice: DateTime.parse(map['recorded_at_device'] as String),
      syncStatus: map['sync_status'] as String? ?? 'pending',
      isFromCache: true,
    );
  }
}
