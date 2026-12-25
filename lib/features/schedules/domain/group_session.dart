import 'dart:convert';

enum SessionType {
  memorization('memorization', 'حفظ'),
  activity('activity', 'نشاط'),
  other('other', 'أخرى');

  const SessionType(this.dbValue, this.labelAr);
  final String dbValue;
  final String labelAr;

  static SessionType fromDb(String value) {
    return SessionType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => SessionType.memorization,
    );
  }
}

class SessionAllowedOps {
  const SessionAllowedOps({
    this.attendance = true,
    this.memorization = true,
    this.rating = true,
  });

  final bool attendance;
  final bool memorization;
  final bool rating;

  factory SessionAllowedOps.fromJson(Map<String, dynamic> json) {
    return SessionAllowedOps(
      attendance: json['attendance'] as bool? ?? true,
      memorization: json['memorization'] as bool? ?? true,
      rating: json['rating'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'attendance': attendance,
      'memorization': memorization,
      'rating': rating,
    };
  }

  factory SessionAllowedOps.fromSqliteValue(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return SessionAllowedOps.fromJson(decoded);
  }

  String toSqliteValue() => jsonEncode(toJson());
}

class GroupSession {
  const GroupSession({
    required this.id,
    this.weeklyScheduleId,
    required this.groupId,
    required this.sessionType,
    required this.allowedOps,
    required this.sessionDate,
    required this.startTime,
    required this.endTime,
    required this.isExceptional,
    this.createdBy,
    this.createdAt,
    required this.updatedAt,
    this.isFromCache = false,
  });

  final String id;
  final String? weeklyScheduleId;
  final String groupId;
  final SessionType sessionType;
  final SessionAllowedOps allowedOps;
  final DateTime sessionDate;
  final String startTime;
  final String endTime;
  final bool isExceptional;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime updatedAt;
  final bool isFromCache;

  factory GroupSession.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    final rawOps = json['allowed_ops'];
    final opsMap = rawOps is Map<String, dynamic>
        ? rawOps
        : rawOps is String
            ? jsonDecode(rawOps) as Map<String, dynamic>
            : const <String, dynamic>{};

    final sessionType = SessionType.fromDb(json['session_type'] as String);
    return GroupSession(
      id: json['id'] as String,
      weeklyScheduleId: json['weekly_schedule_id'] as String?,
      groupId: json['group_id'] as String,
      sessionType: sessionType,
      allowedOps: sessionType == SessionType.other
          ? const SessionAllowedOps(attendance: false, memorization: false, rating: false)
          : SessionAllowedOps.fromJson(opsMap),
      sessionDate: DateTime.parse(json['session_date'] as String),
      startTime: json['start_time'] as String,
      endTime: json['end_time'] as String,
      isExceptional: json['is_exceptional'] as bool? ?? false,
      createdBy: json['created_by'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
      updatedAt: DateTime.parse(json['updated_at'] as String),
      isFromCache: isFromCache,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'weekly_schedule_id': weeklyScheduleId,
      'group_id': groupId,
      'session_type': sessionType.dbValue,
      'allowed_ops': allowedOps.toJson(),
      'session_date': sessionDate.toIso8601String().split('T').first,
      'start_time': startTime,
      'end_time': endTime,
      'is_exceptional': isExceptional,
      if (createdBy != null) 'created_by': createdBy,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'weekly_schedule_id': weeklyScheduleId,
      'group_id': groupId,
      'session_type': sessionType.dbValue,
      'allowed_ops': allowedOps.toSqliteValue(),
      'session_date': sessionDate.toIso8601String().split('T').first,
      'start_time': startTime,
      'end_time': endTime,
      'is_exceptional': isExceptional ? 1 : 0,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory GroupSession.fromSqliteMap(Map<String, dynamic> map) {
    final sessionType = SessionType.fromDb(map['session_type'] as String);
    return GroupSession(
      id: map['id'] as String,
      weeklyScheduleId: map['weekly_schedule_id'] as String?,
      groupId: map['group_id'] as String,
      sessionType: sessionType,
      allowedOps: sessionType == SessionType.other
          ? const SessionAllowedOps(attendance: false, memorization: false, rating: false)
          : SessionAllowedOps.fromSqliteValue(map['allowed_ops'] as String),
      sessionDate: DateTime.parse(map['session_date'] as String),
      startTime: map['start_time'] as String,
      endTime: map['end_time'] as String,
      isExceptional: (map['is_exceptional'] as int? ?? 0) == 1,
      updatedAt: DateTime.parse(map['updated_at'] as String),
      isFromCache: true,
    );
  }
}
