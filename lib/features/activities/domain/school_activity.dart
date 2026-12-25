class SchoolActivity {
  const SchoolActivity({
    required this.id,
    required this.title,
    required this.activityType,
    required this.activityDate,
    this.startTime,
    this.endTime,
    this.location,
    this.targetGroupIds = const [],
    required this.createdBy,
    required this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String activityType;
  final DateTime activityDate;
  final String? startTime;
  final String? endTime;
  final String? location;
  final List<String> targetGroupIds;
  final String createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;

  factory SchoolActivity.fromJson(Map<String, dynamic> json) => SchoolActivity(
        id: json['id'] as String,
        title: json['title'] as String,
        activityType: json['activity_type'] as String,
        activityDate: DateTime.parse(json['activity_date'] as String),
        startTime: json['start_time'] as String?,
        endTime: json['end_time'] as String?,
        location: json['location'] as String?,
        targetGroupIds: (json['target_group_ids'] as List<dynamic>? ?? const [])
            .map((e) => e.toString()).toList(growable: false),
        createdBy: json['created_by'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: json['updated_at'] == null
            ? null
            : DateTime.parse(json['updated_at'] as String),
      );
}
