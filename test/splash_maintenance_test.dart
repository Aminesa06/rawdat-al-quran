import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/services/maintenance_service.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/splash_screen.dart';

void main() {
  final instructorProfile = UserProfile(
    id: 'a0000004-0000-0000-0000-000000000004',
    username: 'inst_1',
    fullName: 'مؤطر 1',
    role: UserRole.instructor,
    isActive: true,
    sessionVersion: 1,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  final adminProfile = UserProfile(
    id: 'a0000001-0000-0000-0000-000000000001',
    username: 'admin_1',
    fullName: 'أدمن',
    role: UserRole.admin,
    isActive: true,
    sessionVersion: 1,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Splash & Maintenance 7 Cases', () {
    test('1. Online + Maintenance OFF -> home for authenticated', () {
      final d = resolveSplashDestination(
        authState: AuthState.authenticated(instructorProfile),
        maintenance: const MaintenanceConfig(enabled: false),
      );
      expect(d.destination, SplashNextDestination.home);
      expect(d.warningMessage, isNull);
    });

    test('2. Online + Maintenance ON -> maintenance for non-admin', () {
      final d = resolveSplashDestination(
        authState: AuthState.authenticated(instructorProfile),
        maintenance: const MaintenanceConfig(enabled: true, message: 'صيانة'),
      );
      expect(d.destination, SplashNextDestination.maintenance);
    });

    test('3. Offline + Cached Maintenance ON -> maintenance', () {
      final d = resolveSplashDestination(
        authState:
            AuthState.authenticated(instructorProfile, isOfflineSession: true),
        maintenance: const MaintenanceConfig(enabled: true, isFromCache: true),
      );
      expect(d.destination, SplashNextDestination.maintenance);
    });

    test(
        '4. Offline + No local cache (unknownOffline) -> home with warning for saved session, login with warning for unauthenticated',
        () {
      final dAuth = resolveSplashDestination(
        authState:
            AuthState.authenticated(instructorProfile, isOfflineSession: true),
        maintenance: const MaintenanceConfig.unknownOffline(),
      );
      expect(dAuth.destination, SplashNextDestination.home);
      expect(dAuth.warningMessage, isNotNull);

      final dUnauth = resolveSplashDestination(
        authState: const AuthState.unauthenticated(),
        maintenance: const MaintenanceConfig.unknownOffline(),
      );
      expect(dUnauth.destination, SplashNextDestination.login);
      expect(dUnauth.warningMessage, isNotNull);
    });

    test('5. Offline saved session + cached maintenance OFF -> home', () {
      final d = resolveSplashDestination(
        authState:
            AuthState.authenticated(instructorProfile, isOfflineSession: true),
        maintenance: const MaintenanceConfig(enabled: false, isFromCache: true),
      );
      expect(d.destination, SplashNextDestination.home);
    });

    test('6. Offline admin CANNOT bypass cached maintenance ON', () {
      final d = resolveSplashDestination(
        authState:
            AuthState.authenticated(adminProfile, isOfflineSession: true),
        maintenance: const MaintenanceConfig(enabled: true, isFromCache: true),
      );
      expect(d.destination, SplashNextDestination.maintenance);
    });

    test('7. Online authenticated admin during maintenance -> home', () {
      final d = resolveSplashDestination(
        authState:
            AuthState.authenticated(adminProfile, isOfflineSession: false),
        maintenance: const MaintenanceConfig(enabled: true),
      );
      expect(d.destination, SplashNextDestination.home);
    });

    test('8. Unauthenticated during maintenance -> login', () {
      final d = resolveSplashDestination(
        authState: const AuthState.unauthenticated(),
        maintenance: const MaintenanceConfig(enabled: true),
      );
      expect(d.destination, SplashNextDestination.login);
    });

    test('9. Authenticated instructor during maintenance -> maintenance', () {
      final d = resolveSplashDestination(
        authState: AuthState.authenticated(instructorProfile),
        maintenance: const MaintenanceConfig(enabled: true),
      );
      expect(d.destination, SplashNextDestination.maintenance);
    });
  });
}
