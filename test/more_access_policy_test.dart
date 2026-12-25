import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/account/presentation/more_screen.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';

void main() {
  test('restricted More entries are limited to Admin and Main Supervisor', () {
    expect(canAccessRestrictedMore(UserRole.admin), isTrue);
    expect(canAccessRestrictedMore(UserRole.mainSupervisor), isTrue);
    expect(canAccessRestrictedMore(UserRole.secondarySupervisor), isFalse);
    expect(canAccessRestrictedMore(UserRole.instructor), isFalse);
    expect(canAccessRestrictedMore(null), isFalse);
  });
}
