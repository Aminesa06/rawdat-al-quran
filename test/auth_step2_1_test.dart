import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';

void main() {
  group('Step 2.1 Auth Models & State', () {
    test('UserProfile converts between JSON and SQLite map', () {
      final now = DateTime.utc(2026, 12, 18, 1, 0);
      final profile = UserProfile.fromJson({
        'id': 'a0000001-0000-0000-0000-000000000001',
        'username': 'ahmed_inst',
        'full_name': 'أحمد المؤطر',
        'role': 'instructor',
        'is_active': true,
        'session_version': 2,
        'updated_at': now.toIso8601String(),
      });

      expect(profile.role, UserRole.instructor);
      expect(profile.isActive, isTrue);
      expect(profile.sessionVersion, 2);

      final sqliteMap = profile.toSqliteMap();
      expect(sqliteMap['is_active'], 1);
      expect(sqliteMap['role'], 'instructor');

      final restored = UserProfile.fromSqliteMap(sqliteMap);
      expect(restored.id, profile.id);
      expect(restored.username, profile.username);
      expect(restored.fullName, profile.fullName);
      expect(restored.role, profile.role);
      expect(restored.isActive, isTrue);
      expect(restored.sessionVersion, 2);
    });

    test('AuthState factory constructors set expected statuses', () {
      const initial = AuthState.initial();
      expect(initial.status, AuthStatus.initial);

      const disabled = AuthState.disabled();
      expect(disabled.status, AuthStatus.disabled);
      expect(disabled.errorMessage, isNotNull);

      const expired = AuthState.sessionExpired();
      expect(expired.status, AuthStatus.sessionExpired);
      expect(expired.errorMessage, isNotNull);
    });
  });
}
