import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/staff/domain/staff_management_policy.dart';
import 'package:rawdat_al_quran/features/staff/domain/staff_member.dart';

void main() {
  group('Staff management policy', () {
    test('only admin and main supervisor can open the school directory', () {
      expect(StaffManagementPolicy.canManageDirectory(UserRole.admin), isTrue);
      expect(StaffManagementPolicy.canManageDirectory(UserRole.mainSupervisor),
          isTrue);
      expect(
          StaffManagementPolicy.canManageDirectory(
              UserRole.secondarySupervisor),
          isFalse);
      expect(StaffManagementPolicy.canManageDirectory(UserRole.instructor),
          isFalse);
    });

    test('directory managers can target only instructor and secondary roles',
        () {
      for (final actor in [UserRole.admin, UserRole.mainSupervisor]) {
        expect(
          StaffManagementPolicy.canManageTargetRole(
              actorRole: actor, targetRole: UserRole.instructor),
          isTrue,
        );
        expect(
          StaffManagementPolicy.canManageTargetRole(
              actorRole: actor, targetRole: UserRole.secondarySupervisor),
          isTrue,
        );
        expect(
          StaffManagementPolicy.canManageTargetRole(
              actorRole: actor, targetRole: UserRole.admin),
          isFalse,
        );
      }
    });

    test('only Admin can create a Main Supervisor', () {
      expect(
        StaffManagementPolicy.canCreateTargetRole(
          actorRole: UserRole.admin,
          targetRole: UserRole.mainSupervisor,
        ),
        isTrue,
      );
      expect(
        StaffManagementPolicy.canCreateTargetRole(
          actorRole: UserRole.mainSupervisor,
          targetRole: UserRole.mainSupervisor,
        ),
        isFalse,
      );
      expect(
        StaffManagementPolicy.canCreateTargetRole(
          actorRole: UserRole.admin,
          targetRole: UserRole.admin,
        ),
        isFalse,
      );
    });

    test('password reset matrix is narrower than directory management', () {
      for (final target in const [
        UserRole.mainSupervisor,
        UserRole.secondarySupervisor,
        UserRole.instructor,
      ]) {
        expect(
          StaffManagementPolicy.canResetPassword(
            actorRole: UserRole.admin,
            targetRole: target,
          ),
          isTrue,
        );
      }
      for (final target in const [
        UserRole.secondarySupervisor,
        UserRole.instructor,
      ]) {
        expect(
          StaffManagementPolicy.canResetPassword(
            actorRole: UserRole.mainSupervisor,
            targetRole: target,
          ),
          isTrue,
        );
      }
      for (final actor in const [
        UserRole.secondarySupervisor,
        UserRole.instructor,
      ]) {
        for (final target in UserRole.values) {
          expect(
            StaffManagementPolicy.canResetPassword(
              actorRole: actor,
              targetRole: target,
            ),
            isFalse,
          );
        }
      }
      expect(
        StaffManagementPolicy.canResetPassword(
          actorRole: UserRole.admin,
          targetRole: UserRole.admin,
        ),
        isFalse,
      );
    });

    test('staff member parses active state and session version', () {
      final member = StaffMember.fromJson({
        'id': 'u-1',
        'username': 'teacher',
        'full_name': 'Teacher',
        'role': 'instructor',
        'is_active': true,
        'session_version': 3,
        'updated_at': '2026-12-21T10:00:00Z',
      });
      expect(member.role, UserRole.instructor);
      expect(member.isActive, isTrue);
      expect(member.sessionVersion, 3);
    });
  });
}
