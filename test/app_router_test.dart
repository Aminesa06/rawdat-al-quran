import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/app/app.dart';
import 'package:rawdat_al_quran/app/router/app_router.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/widgets/role_shell_scaffold.dart';
import 'package:rawdat_al_quran/core/services/maintenance_service.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/presentation/students_providers.dart';
import 'support/test_app_update_override.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._initialState)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final AuthState _initialState;

  @override
  Future<AuthState> restoreSession() async => _initialState;

  @override
  Future<void> signOut() async {}
}

class _FakeMaintenanceService extends MaintenanceService {
  _FakeMaintenanceService(this._config)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final MaintenanceConfig _config;

  @override
  Future<MaintenanceConfig> fetchMaintenanceStatus() async => _config;
}

UserProfile _profileFor(UserRole role) {
  return UserProfile(
    id: 'a0000001-0000-0000-0000-000000000001',
    username: 'user_${role.dbValue}',
    fullName: 'مستخدم ${role.dbValue}',
    role: role,
    isActive: true,
    sessionVersion: 1,
    updatedAt: DateTime.utc(2026, 12, 18),
  );
}

List<Override> _roleHomeDataOverrides() => [
      appUpdateServiceOverride(),
      groupsListProvider.overrideWith(
        (ref) async => const <SchoolGroup>[],
      ),
      studentsListProvider.overrideWith(
        (ref) async => const <Student>[],
      ),
    ];

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('GoRouter Auth & Role Guards (Step 2.2.3)', () {
    testWidgets(
        'unauthenticated user trying to open /admin is redirected to /login',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceOverride(),
            authRepositoryProvider.overrideWithValue(
                _FakeAuthRepo(const AuthState.unauthenticated())),
            maintenanceServiceProvider.overrideWithValue(
                _FakeMaintenanceService(
                    const MaintenanceConfig(enabled: false))),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
          tester.element(find.byType(RawdatAlQuranApp)));
      container.read(appRouterProvider).go(AppRoutes.adminHome);
      await tester.pumpAndSettle();

      expect(find.text('تسجيل الدخول'), findsWidgets);
    });

    testWidgets(
        'each role is routed to its own home and blocked from other role routes',
        (tester) async {
      for (final role in UserRole.values) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(
                _FakeAuthRepo(AuthState.authenticated(_profileFor(role))),
              ),
              maintenanceServiceProvider.overrideWithValue(
                _FakeMaintenanceService(
                    const MaintenanceConfig(enabled: false)),
              ),
            ..._roleHomeDataOverrides(),
            ],
            child: const RawdatAlQuranApp(),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
            tester.element(find.byType(RawdatAlQuranApp)));
        expect(
          container
              .read(appRouterProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          AppRoutes.homeForRole(role),
        );

        // محاولة فتح مسار دور آخر
        final forbidden = role == UserRole.admin
            ? AppRoutes.instructorHome
            : AppRoutes.adminHome;
        container.read(appRouterProvider).go(forbidden);
        await tester.pumpAndSettle();

        expect(
          container
              .read(appRouterProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          AppRoutes.homeForRole(role),
        );
      }
    });

    testWidgets('signing out redirects authenticated user to /login',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                  AuthState.authenticated(_profileFor(UserRole.instructor))),
            ),
            maintenanceServiceProvider.overrideWithValue(
              _FakeMaintenanceService(const MaintenanceConfig(enabled: false)),
            ),
            ..._roleHomeDataOverrides(),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
          tester.element(find.byType(RawdatAlQuranApp)));
      await container.read(authControllerProvider.notifier).signOut();
      await tester.pumpAndSettle();

      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.login,
      );
    });

    testWidgets('opens a sub-screen on the root navigator and returns to shell',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(
                AuthState.authenticated(_profileFor(UserRole.admin)),
              ),
            ),
            maintenanceServiceProvider.overrideWithValue(
              _FakeMaintenanceService(
                const MaintenanceConfig(enabled: false),
              ),
            ),
              ..._roleHomeDataOverrides(),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RawdatAlQuranApp)),
      );
      final router = container.read(appRouterProvider);
      router.go('${AppRoutes.adminHome}/more/account');
      await tester.pumpAndSettle();

      expect(find.text('حسابي'), findsWidgets);
      router.pop();
      await tester.pumpAndSettle();

      expect(find.byType(RoleShellScaffold), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });
}
