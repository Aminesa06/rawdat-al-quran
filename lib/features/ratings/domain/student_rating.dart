class StudentRating {
  const StudentRating({
    required this.id,
    required this.sessionId,
    required this.studentId,
    required this.stars,
    this.comment,
    required this.ratedBy,
    required this.recordedAtDevice,
    this.syncedAtServer,
    this.isLateEntry = false,
    this.updatedAt,
    this.syncStatus = 'synced',
    this.isFromCache = false,
  }) : assert(stars >= 1 && stars <= 5);

  final String id;
  final String sessionId;
  final String studentId;
  final int stars;
  final String? comment;
  final String ratedBy;
  final DateTime recordedAtDevice;
  final DateTime? syncedAtServer;
  final bool isLateEntry;
  final DateTime? updatedAt;
  final String syncStatus;
  final bool isFromCache;

  factory StudentRating.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return StudentRating(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      studentId: json['student_id'] as String,
      stars: json['stars'] as int,
      comment: json['comment'] as String?,
      ratedBy: json['rated_by'] as String,
      recordedAtDevice: DateTime.parse(json['recorded_at_device'] as String),
      syncedAtServer: json['synced_at_server'] != null
          ? DateTime.parse(json['synced_at_server'] as String)
          : null,
      isLateEntry: json['is_late_entry'] as bool? ?? false,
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
      'stars': stars,
      'comment': comment,
      'rated_by': ratedBy,
      'recorded_at_device': recordedAtDevice.toIso8601String(),
      'is_late_entry': isLateEntry,
    };
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'session_id': sessionId,
      'student_id': studentId,
      'stars': stars,
      'comment': comment,
      'rated_by': ratedBy,
      'recorded_at_device': recordedAtDevice.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory StudentRating.fromSqliteMap(Map<String, dynamic> map) {
    return StudentRating(
      id: map['id'] as String,
      sessionId: map['session_id'] as String,
      studentId: map['student_id'] as String,
      stars: map['stars'] as int,
      comment: map['comment'] as String?,
      ratedBy: map['rated_by'] as String,
      recordedAtDevice: DateTime.parse(map['recorded_at_device'] as String),
      syncStatus: map['sync_status'] as String? ?? 'pending',
      isFromCache: true,
    );
  }
}
