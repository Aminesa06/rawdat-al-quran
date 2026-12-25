import '../../auth/domain/user_profile.dart';

abstract final class StaffManagementPolicy {
  static const staffRoles = {
    UserRole.secondarySupervisor,
    UserRole.instructor,
  };

  static const directoryRoles = {
    UserRole.mainSupervisor,
    UserRole.secondarySupervisor,
    UserRole.instructor,
  };

  static bool canManageDirectory(UserRole role) {
    return role == UserRole.admin || role == UserRole.mainSupervisor;
  }

  static bool canManageTargetRole({
    required UserRole actorRole,
    required UserRole targetRole,
  }) {
    return canManageDirectory(actorRole) && staffRoles.contains(targetRole);
  }

  static bool canResetPassword({
    required UserRole actorRole,
    required UserRole targetRole,
  }) {
    if (actorRole == UserRole.admin) {
      return directoryRoles.contains(targetRole);
    }
    if (actorRole == UserRole.mainSupervisor) {
      return targetRole == UserRole.secondarySupervisor ||
          targetRole == UserRole.instructor;
    }
    return false;
  }

  /// Creation is intentionally broader for Admin: only Admin may create a
  /// Main Supervisor. No caller may create or promote an Admin.
  static bool canCreateTargetRole({
    required UserRole actorRole,
    required UserRole targetRole,
  }) {
    if (targetRole == UserRole.admin ||
        actorRole == UserRole.instructor ||
        actorRole == UserRole.secondarySupervisor) {
      return false;
    }
    if (targetRole == UserRole.mainSupervisor) {
      return actorRole == UserRole.admin;
    }
    return actorRole == UserRole.admin || actorRole == UserRole.mainSupervisor;
  }
}
