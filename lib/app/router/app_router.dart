import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/maintenance_service.dart';
import '../../core/services/app_update_service.dart';
import '../../core/widgets/role_shell_scaffold.dart';
import '../../features/account/presentation/change_password_screen.dart';
import '../../features/account/presentation/contact_us_screen.dart';
import '../../features/account/presentation/more_screen.dart';
import '../../features/account/presentation/my_account_screen.dart';
import '../../features/auth/domain/auth_state.dart';
import '../../features/auth/domain/user_profile.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/maintenance_screen.dart';
import '../../features/auth/presentation/maintenance_settings_screen.dart';
import '../../features/auth/presentation/seasonal_logo_settings_screen.dart';
import '../../features/auth/presentation/app_update_required_screen.dart';
import '../../features/account/presentation/contact_settings_screen.dart';
import '../../features/auth/presentation/splash_screen.dart';
import '../../features/announcements/presentation/announcements_screen.dart';
import '../../features/activities/presentation/school_activities_screen.dart';
import '../../features/backup/presentation/backup_restore_screen.dart';
import '../../features/documents/presentation/administrative_documents_screen.dart';
import '../../features/students/presentation/student_csv_screen.dart';
import '../../features/dashboard/presentation/role_home_screen.dart';
import '../../features/groups/presentation/assign_instructor_screen.dart';
import '../../features/groups/presentation/group_details_screen.dart';
import '../../features/groups/presentation/group_form_screen.dart';
import '../../features/groups/presentation/groups_list_screen.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/schedules/presentation/weekly_schedule_screen.dart';
import '../../features/staff/presentation/staff_management_screen.dart';
import '../../features/staff/presentation/staff_form_screen.dart';
import '../../features/students/presentation/student_form_screen.dart';
import '../../features/students/presentation/student_profile_screen.dart';
import '../../features/students/presentation/students_list_screen.dart';
import '../../core/sync/presentation/sync_blocked_screen.dart';

abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String maintenance = '/maintenance';
  static const String updateRequired = '/update-required';
  static const String blockedSync = '/sync/blocked';
  static const String adminHome = '/admin';
  static const String mainSupervisorHome = '/main-supervisor';
  static const String secondarySupervisorHome = '/secondary-supervisor';
  static const String instructorHome = '/instructor';

  static String homeForRole(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return adminHome;
      case UserRole.mainSupervisor:
        return mainSupervisorHome;
      case UserRole.secondarySupervisor:
        return secondarySupervisorHome;
      case UserRole.instructor:
        return instructorHome;
    }
  }
}

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    ref.listen<AuthState>(authControllerProvider, (_, __) => notifyListeners());
    ref.listen<MaintenanceConfig>(
        maintenanceConfigProvider, (_, __) => notifyListeners());
  }
}

class _TabPlaceholderScreen extends StatelessWidget {
  const _TabPlaceholderScreen({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(title),
    );
  }
}

final _rootNavigatorKey = GlobalKey<NavigatorState>();

StatefulShellRoute _buildRoleShell({
  required UserRole role,
  required String basePath,
  required List<String> subPaths,
}) {
  final items = navItemsForRole(role);

  return StatefulShellRoute.indexedStack(
    builder: (context, state, navigationShell) {
      final currentIndex = navigationShell.currentIndex;
      return RoleShellScaffold(
        role: role,
        title: items[currentIndex].label,
        currentIndex: currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == currentIndex,
          );
        },
        body: navigationShell,
      );
    },
    branches: List.generate(items.length, (index) {
      final path = index == 0 ? basePath : '$basePath/${subPaths[index]}';
      return StatefulShellBranch(
        routes: [
          GoRoute(
            path: path,
            builder: (context, state) {
              if (index == 0) {
                return RoleHomeScreen(role: role);
              }
              if (subPaths[index] == 'more') {
                return const MoreScreen();
              }
              if (subPaths[index] == 'groups') {
                return const GroupsListScreen();
              }
              if (subPaths[index] == 'students') {
                return const StudentsListScreen();
              }
              if (subPaths[index] == 'schedule') {
                return const WeeklyScheduleScreen(embedded: true);
              }
              if (subPaths[index] == 'staff') {
                return const StaffManagementScreen(embedded: true);
              }
              if (subPaths[index] == 'announcements') {
                return const AnnouncementsScreen();
              }
              return _TabPlaceholderScreen(title: items[index].label);
            },
            routes: subPaths[index] == 'more'
                ? [
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'account',
                      builder: (context, state) => const MyAccountScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'change-password',
                      builder: (context, state) => const ChangePasswordScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'contact',
                      builder: (context, state) => const ContactUsScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'schedule',
                      builder: (context, state) => const WeeklyScheduleScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'reports',
                      builder: (context, state) => const ReportsScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'maintenance-settings',
                      builder: (context, state) =>
                          const MaintenanceSettingsScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'contact-settings',
                      builder: (context, state) =>
                          const ContactSettingsScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'seasonal-logo-settings',
                      builder: (context, state) =>
                          const SeasonalLogoSettingsScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'activities',
                      builder: (context, state) =>
                          const SchoolActivitiesScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'backup',
                      builder: (context, state) => const BackupRestoreScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'documents',
                      builder: (context, state) =>
                          const AdministrativeDocumentsScreen(),
                    ),
                    GoRoute(
                      parentNavigatorKey: _rootNavigatorKey,
                      path: 'student-csv',
                      builder: (context, state) => const StudentCsvScreen(),
                    ),
                  ]
                : subPaths[index] == 'groups'
                    ? [
                        GoRoute(
                          parentNavigatorKey: _rootNavigatorKey,
                          path: 'create',
                          builder: (context, state) => const GroupFormScreen(),
                        ),
                        GoRoute(
                          parentNavigatorKey: _rootNavigatorKey,
                          path: ':groupId',
                          builder: (context, state) {
                            final groupId =
                                state.pathParameters['groupId'] ?? '';
                            return GroupDetailsScreen(groupId: groupId);
                          },
                          routes: [
                            GoRoute(
                              parentNavigatorKey: _rootNavigatorKey,
                              path: 'edit',
                              builder: (context, state) {
                                final groupId =
                                    state.pathParameters['groupId'] ?? '';
                                return GroupFormScreen(groupId: groupId);
                              },
                            ),
                            GoRoute(
                              parentNavigatorKey: _rootNavigatorKey,
                              path: 'assign-instructor',
                              builder: (context, state) {
                                final groupId =
                                    state.pathParameters['groupId'] ?? '';
                                return AssignInstructorScreen(groupId: groupId);
                              },
                            ),
                          ],
                        ),
                      ]
                    : subPaths[index] == 'staff'
                        ? [
                            GoRoute(
                              parentNavigatorKey: _rootNavigatorKey,
                              path: 'create',
                              builder: (context, state) =>
                                  const StaffFormScreen(),
                            ),
                            GoRoute(
                              parentNavigatorKey: _rootNavigatorKey,
                              path: ':staffId',
                              builder: (context, state) => StaffFormScreen(
                                staffId: state.pathParameters['staffId'],
                              ),
                            ),
                          ]
                        : subPaths[index] == 'students'
                            ? [
                                GoRoute(
                                  parentNavigatorKey: _rootNavigatorKey,
                                  path: 'create',
                                  builder: (context, state) =>
                                      StudentFormScreen(
                                    initialGroupId:
                                        state.uri.queryParameters['groupId'],
                                  ),
                                ),
                                GoRoute(
                                  parentNavigatorKey: _rootNavigatorKey,
                                  path: ':studentId',
                                  builder: (context, state) {
                                    final studentId =
                                        state.pathParameters['studentId'] ?? '';
                                    return StudentProfileScreen(
                                        studentId: studentId);
                                  },
                                ),
                                GoRoute(
                                  parentNavigatorKey: _rootNavigatorKey,
                                  path: ':studentId/edit',
                                  builder: (context, state) {
                                    final studentId =
                                        state.pathParameters['studentId'] ?? '';
                                    return StudentFormScreen(
                                        studentId: studentId);
                                  },
                                ),
                              ]
                            : const [],
          ),
        ],
      );
    }),
  );
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: AppRoutes.splash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final maintenance = ref.read(maintenanceConfigProvider);
      final location = state.matchedLocation;
      if (authState.status == AuthStatus.initial ||
          authState.status == AuthStatus.checking) {
        // ابق في صفحة الدخول أثناء التحقق
        if (location == AppRoutes.login) return null;
        return location == AppRoutes.splash ? null : AppRoutes.splash;
      }
      final isAuthenticated = authState.status == AuthStatus.authenticated;
      final isOnlineAdmin = isAuthenticated &&
          !authState.isOfflineSession &&
          authState.profile?.role == UserRole.admin;

      final update = ref.read(appUpdateProvider);
      if (update.kind == AppUpdateKind.required &&
          location != AppRoutes.updateRequired) {
        return AppRoutes.updateRequired;
      }

      if (location == AppRoutes.updateRequired) {
        return update.kind == AppUpdateKind.required
            ? null
            : (isAuthenticated
                ? AppRoutes.homeForRole(authState.profile!.role)
                : AppRoutes.login);
      }

      if (maintenance.enabled && !isOnlineAdmin) {
        if (!isAuthenticated && location == AppRoutes.login) return null;
        return location == AppRoutes.maintenance ? null : AppRoutes.maintenance;
      }

      if (!isAuthenticated) {
        return location == AppRoutes.login ? null : AppRoutes.login;
      }

      if (location == AppRoutes.blockedSync) return null;

      final role = authState.profile?.role;
      if (role == null) {
        return location == AppRoutes.login ? null : AppRoutes.login;
      }

      final allowedPrefix = AppRoutes.homeForRole(role);
      if (location == AppRoutes.splash ||
          location == AppRoutes.login ||
          location == AppRoutes.maintenance) {
        return allowedPrefix;
      }

      if (location != allowedPrefix &&
          !location.startsWith('$allowedPrefix/')) {
        return allowedPrefix;
      }

      final canManageGroups =
          role == UserRole.admin || role == UserRole.mainSupervisor;
      if (!canManageGroups &&
          (location.endsWith('/groups/create') || location.endsWith('/edit'))) {
        return allowedPrefix;
      }

      if (role == UserRole.instructor &&
          location.endsWith('/assign-instructor')) {
        return allowedPrefix;
      }

      if ((role != UserRole.admin && role != UserRole.mainSupervisor) &&
          location.endsWith('/staff')) {
        return allowedPrefix;
      }

      if (role != UserRole.admin &&
          role != UserRole.mainSupervisor &&
          location.endsWith('/more/reports')) {
        return allowedPrefix;
      }

      if (!canAccessRestrictedMore(role) &&
          (location.startsWith('$allowedPrefix/more/backup') ||
              location.startsWith('$allowedPrefix/more/documents') ||
              location.startsWith('$allowedPrefix/more/student-csv'))) {
        return allowedPrefix;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.maintenance,
        builder: (context, state) => const MaintenanceScreen(),
      ),
      GoRoute(
        path: AppRoutes.updateRequired,
        builder: (context, state) => const AppUpdateRequiredScreen(),
      ),
      GoRoute(
        path: AppRoutes.blockedSync,
        builder: (context, state) => const SyncBlockedScreen(),
      ),
      _buildRoleShell(
        role: UserRole.admin,
        basePath: AppRoutes.adminHome,
        subPaths: const ['', 'students', 'groups', 'staff', 'more'],
      ),
      _buildRoleShell(
        role: UserRole.mainSupervisor,
        basePath: AppRoutes.mainSupervisorHome,
        subPaths: const ['', 'students', 'groups', 'staff', 'more'],
      ),
      _buildRoleShell(
        role: UserRole.secondarySupervisor,
        basePath: AppRoutes.secondarySupervisorHome,
        subPaths: const ['', 'students', 'groups', 'schedule', 'more'],
      ),
      _buildRoleShell(
        role: UserRole.instructor,
        basePath: AppRoutes.instructorHome,
        subPaths: const ['', 'groups', 'schedule', 'announcements', 'more'],
      ),
    ],
  );
});
