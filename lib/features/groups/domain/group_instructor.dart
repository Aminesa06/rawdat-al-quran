enum InstructorRoleType {
  primary('primary', 'مؤطّر أساسي'),
  assistant('assistant', 'مؤطّر مساعد');

  const InstructorRoleType(this.dbValue, this.labelAr);
  final String dbValue;
  final String labelAr;

  static InstructorRoleType fromDb(String value) {
    return InstructorRoleType.values.firstWhere(
      (r) => r.dbValue == value,
      orElse: () => InstructorRoleType.primary,
    );
  }
}

class GroupInstructor {
  const GroupInstructor({
    required this.groupId,
    required this.instructorId,
    required this.roleType,
    required this.assignedAt,
  });

  final String groupId;
  final String instructorId;
  final InstructorRoleType roleType;
  final DateTime assignedAt;

  factory GroupInstructor.fromJson(Map<String, dynamic> json) {
    return GroupInstructor(
      groupId: json['group_id'] as String,
      instructorId: json['instructor_id'] as String,
      roleType: InstructorRoleType.fromDb(json['role_type'] as String? ?? 'primary'),
      assignedAt: DateTime.parse(json['assigned_at'] as String),
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'group_id': groupId,
      'instructor_id': instructorId,
      'role_type': roleType.dbValue,
      'assigned_at': assignedAt.toIso8601String(),
    };
  }

  factory GroupInstructor.fromSqliteMap(Map<String, dynamic> map) {
    return GroupInstructor(
      groupId: map['group_id'] as String,
      instructorId: map['instructor_id'] as String,
      roleType: InstructorRoleType.fromDb(map['role_type'] as String? ?? 'primary'),
      assignedAt: DateTime.parse(map['assigned_at'] as String),
    );
  }
}

class AssignableInstructor {
  const AssignableInstructor({
    required this.id,
    required this.fullName,
    required this.username,
  });

  final String id;
  final String fullName;
  final String username;

  factory AssignableInstructor.fromJson(Map<String, dynamic> json) {
    return AssignableInstructor(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      username: json['username'] as String,
    );
  }
}

class GroupInstructorDetail {
  const GroupInstructorDetail({
    required this.groupId,
    required this.instructorId,
    required this.fullName,
    required this.roleType,
    this.isFromCache = false,
  });

  final String groupId;
  final String instructorId;
  final String fullName;
  final InstructorRoleType roleType;
  final bool isFromCache;
}

class SecondarySupervisorOption {
  const SecondarySupervisorOption({
    required this.id,
    required this.fullName,
    required this.username,
  });

  final String id;
  final String fullName;
  final String username;

  factory SecondarySupervisorOption.fromJson(Map<String, dynamic> json) {
    return SecondarySupervisorOption(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      username: json['username'] as String,
    );
  }
}
