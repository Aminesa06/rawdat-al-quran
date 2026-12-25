class StudentHistoryEntry {
  const StudentHistoryEntry({
    required this.id,
    required this.studentId,
    required this.snapshot,
    required this.changeType,
    required this.changedBy,
    required this.changedAt,
  });

  final String id;
  final String studentId;
  final Map<String, dynamic> snapshot;
  final String changeType;
  final String changedBy;
  final DateTime changedAt;

  factory StudentHistoryEntry.fromJson(Map<String, dynamic> json) {
    return StudentHistoryEntry(
      id: json['id'] as String,
      studentId: json['student_id'] as String,
      snapshot: Map<String, dynamic>.from(json['snapshot'] as Map),
      changeType: json['change_type'] as String,
      changedBy: json['changed_by'] as String,
      changedAt: DateTime.parse(json['changed_at'] as String),
    );
  }
}
