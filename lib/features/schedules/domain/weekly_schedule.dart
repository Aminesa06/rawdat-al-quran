class WeeklySchedule {
  const WeeklySchedule({
    required this.id,
    required this.groupId,
    required this.weekStartDate,
    this.copiedFromWeekId,
    required this.createdBy,
    required this.createdAt,
    this.isFromCache = false,
  });

  final String id;
  final String groupId;
  final DateTime weekStartDate;
  final String? copiedFromWeekId;
  final String createdBy;
  final DateTime createdAt;
  final bool isFromCache;

  factory WeeklySchedule.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return WeeklySchedule(
      id: json['id'] as String,
      groupId: json['group_id'] as String,
      weekStartDate: DateTime.parse(json['week_start_date'] as String),
      copiedFromWeekId: json['copied_from_week_id'] as String?,
      createdBy: json['created_by'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      isFromCache: isFromCache,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'group_id': groupId,
      'week_start_date': weekStartDate.toIso8601String().split('T').first,
      'copied_from_week_id': copiedFromWeekId,
      'created_by': createdBy,
      'created_at': createdAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'group_id': groupId,
      'week_start_date': weekStartDate.toIso8601String().split('T').first,
      'copied_from_week_id': copiedFromWeekId,
      'created_by': createdBy,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory WeeklySchedule.fromSqliteMap(Map<String, dynamic> map) {
    return WeeklySchedule(
      id: map['id'] as String,
      groupId: map['group_id'] as String,
      weekStartDate: DateTime.parse(map['week_start_date'] as String),
      copiedFromWeekId: map['copied_from_week_id'] as String?,
      createdBy: map['created_by'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      isFromCache: true,
    );
  }
}
