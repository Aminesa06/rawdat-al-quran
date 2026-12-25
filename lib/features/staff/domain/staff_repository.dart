import 'staff_member.dart';

abstract class StaffRepository {
  Future<List<StaffMember>> fetchStaff({String query = ''});

  Future<StaffMember> createStaff({
    required String username,
    required String fullName,
    required String password,
    required String role,
    String? groupId,
    required String idempotencyKey,
  });

  Future<StaffMember> updateStaff({
    required StaffMember member,
    required String fullName,
    required bool isActive,
    required String role,
  });

  Future<StaffMember> resetPassword({
    required StaffMember member,
    required String newPassword,
  });

  Future<StaffMember> updateInstructorName({
    required String instructorId,
    required String fullName,
  });
}
