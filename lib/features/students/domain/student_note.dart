class StudentNote {
  const StudentNote({
    required this.id,
    required this.studentId,
    required this.authorId,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String studentId;
  final String authorId;
  final String content;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory StudentNote.fromJson(Map<String, dynamic> json) {
    return StudentNote(
      id: json['id'] as String,
      studentId: json['student_id'] as String,
      authorId: json['author_id'] as String,
      content: json['content'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'student_id': studentId,
      'author_id': authorId,
      'content': content,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
