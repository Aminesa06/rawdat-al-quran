class StudentTransfer {
  const StudentTransfer({
    required this.id,
    required this.studentId,
    this.fromGroupId,
    required this.toGroupId,
    required this.transferredBy,
    required this.transferredAt,
    this.notes,
  });

  final String id;
  final String studentId;
  final String? fromGroupId;
  final String toGroupId;
  final String transferredBy;
  final DateTime transferredAt;
  final String? notes;

  factory StudentTransfer.fromJson(Map<String, dynamic> json) {
    return StudentTransfer(
      id: json['id'] as String,
      studentId: json['student_id'] as String,
      fromGroupId: json['from_group_id'] as String?,
      toGroupId: json['to_group_id'] as String,
      transferredBy: json['transferred_by'] as String,
      transferredAt: DateTime.parse(json['transferred_at'] as String),
      notes: json['notes'] as String?,
    );
  }
}
