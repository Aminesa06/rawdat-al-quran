import '../../auth/domain/user_profile.dart';

class StaffMember {
  const StaffMember({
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

  factory StaffMember.fromJson(Map<String, dynamic> json) {
    return StaffMember(
      id: json['id'] as String,
      username: json['username'] as String,
      fullName: json['full_name'] as String,
      role: UserRole.fromDb(json['role'] as String),
      isActive: json['is_active'] as bool? ?? true,
      sessionVersion: json['session_version'] as int? ?? 1,
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}
