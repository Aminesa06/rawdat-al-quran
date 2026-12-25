enum UserRole {
  admin('admin'),
  mainSupervisor('main_supervisor'),
  secondarySupervisor('secondary_supervisor'),
  instructor('instructor');

  const UserRole(this.dbValue);
  final String dbValue;

  static UserRole fromDb(String value) {
    return UserRole.values.firstWhere(
      (r) => r.dbValue == value,
      orElse: () => UserRole.instructor,
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.fullName,
    required this.role,
    required this.isActive,
    required this.sessionVersion,
    required this.updatedAt,
  });

  final String id;
  final String username;
  final String fullName;
  final UserRole role;
  final bool isActive;
  final int sessionVersion;
  final DateTime updatedAt;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      username: json['username'] as String,
      fullName: json['full_name'] as String,
      role: UserRole.fromDb(json['role'] as String),
      isActive: json['is_active'] as bool? ?? true,
      sessionVersion: json['session_version'] as int? ?? 1,
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'username': username,
      'full_name': fullName,
      'role': role.dbValue,
      'is_active': isActive ? 1 : 0,
      'session_version': sessionVersion,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory UserProfile.fromSqliteMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      username: map['username'] as String,
      fullName: map['full_name'] as String,
      role: UserRole.fromDb(map['role'] as String),
      isActive: (map['is_active'] as int? ?? 0) == 1,
      sessionVersion: map['session_version'] as int? ?? 1,
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
