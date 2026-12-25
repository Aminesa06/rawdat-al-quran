import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:go_router/go_router.dart';
import 'package:rawdat_al_quran/app/app.dart';
import 'package:rawdat_al_quran/app/router/app_router.dart';
import 'package:rawdat_al_quran/app/theme/app_colors.dart';
import 'package:rawdat_al_quran/app/theme/app_spacing.dart';
import 'package:rawdat_al_quran/app/theme/app_theme.dart';
import 'package:rawdat_al_quran/app/theme/app_typography.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/maintenance_service.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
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

class _CounterTab extends StatefulWidget {
  const _CounterTab();

  @override
  State<_CounterTab> createState() => _CounterTabState();
}

class _CounterTabState extends State<_CounterTab> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('count:$_count'),
        ElevatedButton(
          onPressed: () => setState(() => _count++),
          child: const Text('increment'),
        ),
      ],
    );
  }
}

Future<void> pumpInstructorApp(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appUpdateServiceOverride(),
        authRepositoryProvider.overrideWithValue(
          _FakeAuthRepo(
            AuthState.authenticated(_profileFor(UserRole.instructor)),
          ),
        ),
        maintenanceServiceProvider.overrideWithValue(
          _FakeMaintenanceService(
            const MaintenanceConfig(enabled: false),
          ),
        ),
      ],
      child: const RawdatAlQuranApp(),
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('StatefulShellRoute Role Navigation (Step 2.3.2)', () {
    testWidgets('instructor switches tabs and preserves branch navigation',
        (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('أفواجي'), findsOneWidget);
      expect(find.text('الإعلانات'), findsOneWidget);

      await tester.tap(find.text('أفواجي'));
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
        '${AppRoutes.instructorHome}/groups',
      );

      // محاولة فتح مسار الأدمن -> يُعاد توجيهه إلى مسار المؤطر
      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
      await tester.pumpAndSettle();
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.instructorHome,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets(
      'diagnostic: builds RawdatAlQuranApp without navigation',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appUpdateServiceOverride(),
              authRepositoryProvider.overrideWithValue(
                _FakeAuthRepo(
                  AuthState.authenticated(_profileFor(UserRole.instructor)),
                ),
              ),
              maintenanceServiceProvider.overrideWithValue(
                _FakeMaintenanceService(
                  const MaintenanceConfig(enabled: false),
                ),
              ),
            ],
            child: const RawdatAlQuranApp(),
          ),
        );

        await tester.pump();

        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );

    testWidgets('diagnostic A: initial app settles', (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();
    });

    testWidgets('diagnostic B: groups tab navigation', (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();

      final groupsDestination = find.byType(NavigationDestination).at(1);

      expect(groupsDestination, findsOneWidget);

      await tester.tap(groupsDestination);
      await tester.pumpAndSettle();
    });

    testWidgets('diagnostic C: forbidden admin navigation', (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RawdatAlQuranApp)),
      );

      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
      await tester.pumpAndSettle();
    });

    testWidgets('diagnostic E: original text finders with full navigation',
        (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('أفواجي'), findsOneWidget);
      expect(find.text('الإعلانات'), findsOneWidget);

      await tester.tap(find.text('أفواجي'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RawdatAlQuranApp)),
      );
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '${AppRoutes.instructorHome}/groups',
      );

      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
      await tester.pumpAndSettle();
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.instructorHome,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic D: redirected route assertion', (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RawdatAlQuranApp)),
      );

      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
      await tester.pumpAndSettle();

      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.instructorHome,
      );
    });

    testWidgets('diagnostic F: traced full navigation', (tester) async {
      debugPrint('F: before pumpInstructorApp');
      await pumpInstructorApp(tester);
      debugPrint('F: after pumpInstructorApp');

      debugPrint('F: before first pumpAndSettle');
      await tester.pumpAndSettle();
      debugPrint('F: after first pumpAndSettle');

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('أفواجي'), findsOneWidget);
      expect(find.text('الإعلانات'), findsOneWidget);

      debugPrint('F: before groups tap');
      await tester.tap(find.text('أفواجي'));
      debugPrint('F: after groups tap');

      debugPrint('F: before groups pumpAndSettle');
      await tester.pumpAndSettle();
      debugPrint('F: after groups pumpAndSettle');

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RawdatAlQuranApp)),
      );
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '${AppRoutes.instructorHome}/groups',
      );

      debugPrint('F: before router.go to admin students');
      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
      debugPrint('F: after router.go to admin students');

      debugPrint('F: before redirect pumpAndSettle');
      await tester.pumpAndSettle();
      debugPrint('F: after redirect pumpAndSettle');

      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.instructorHome,
      );

      debugPrint('F: before pumpWidget SizedBox');
      await tester.pumpWidget(const SizedBox());
      debugPrint('F: after pumpWidget SizedBox');

      debugPrint('F: before final pump');
      await tester.pump();
      debugPrint('F: after final pump');
    });

    testWidgets('diagnostic G: minimal text widget lifecycle', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Text('System fonts diagnostic')),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic H: ProviderScope minimal widget lifecycle',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Text('ProviderScope diagnostic'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic I: minimal GoRouter lifecycle', (tester) async {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(
              body: Text('GoRouter diagnostic'),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic J: minimal StatefulShellRoute lifecycle',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/first',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, navigationShell) {
              return Scaffold(
                body: navigationShell,
                bottomNavigationBar: NavigationBar(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: navigationShell.goBranch,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.looks_one),
                      label: 'First',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.looks_two),
                      label: 'Second',
                    ),
                  ],
                ),
              );
            },
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/first',
                    builder: (_, __) => const Scaffold(
                      body: Text('First branch'),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/second',
                    builder: (_, __) => const Scaffold(
                      body: Text('Second branch'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic K: ProviderScope with StatefulShellRoute lifecycle',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/first',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, navigationShell) {
              return Scaffold(
                body: navigationShell,
                bottomNavigationBar: NavigationBar(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: navigationShell.goBranch,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.looks_one),
                      label: 'First',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.looks_two),
                      label: 'Second',
                    ),
                  ],
                ),
              );
            },
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/first',
                    builder: (_, __) => const Scaffold(
                      body: Text('First branch'),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/second',
                    builder: (_, __) => const Scaffold(
                      body: Text('Second branch'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic L: instructor app initial lifecycle',
        (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic M: real app theme lifecycle', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: Text('App theme diagnostic'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic N: app theme without GoogleFonts textTheme',
        (tester) async {
      final themeWithoutGoogleFonts = AppTheme.light.copyWith(
        textTheme: ThemeData.light().textTheme,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: themeWithoutGoogleFonts,
          home: const Scaffold(
            body: Text('Theme without GoogleFonts diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic O: default ThemeData lifecycle', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: const Scaffold(
            body: Text('Default ThemeData diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic P: AppTheme without Material3', (tester) async {
      final themeWithoutMaterial3 = AppTheme.light.copyWith(
        useMaterial3: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: themeWithoutMaterial3,
          home: const Scaffold(
            body: Text('AppTheme without Material3 diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic Q: minimal custom ThemeData lifecycle',
        (tester) async {
      final minimalTheme = ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: minimalTheme,
          home: const Scaffold(
            body: Text('Minimal custom theme diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic R: custom ColorScheme lifecycle', (tester) async {
      final theme = ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.light(
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          tertiary: AppColors.accent,
          surface: AppColors.surface,
          error: AppColors.error,
          onPrimary: Colors.white,
          onSecondary: Colors.white,
          onSurface: AppColors.textPrimary,
          onError: Colors.white,
          outline: AppColors.border,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Text('Custom ColorScheme diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic S: custom AppBarTheme lifecycle', (tester) async {
      final theme = ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.light(
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          tertiary: AppColors.accent,
          surface: AppColors.surface,
          error: AppColors.error,
          onPrimary: Colors.white,
          onSecondary: Colors.white,
          onSurface: AppColors.textPrimary,
          onError: Colors.white,
          outline: AppColors.border,
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: AppTypography.appBarTitle,
          shape: const Border(
            bottom: BorderSide(
              color: AppColors.border,
              width: AppSpacing.cardBorderWidth,
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Text('Custom AppBarTheme diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic T: custom CardThemeData lifecycle', (tester) async {
      final theme = ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.light(
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          tertiary: AppColors.accent,
          surface: AppColors.surface,
          error: AppColors.error,
          onPrimary: Colors.white,
          onSecondary: Colors.white,
          onSurface: AppColors.textPrimary,
          onError: Colors.white,
          outline: AppColors.border,
        ),
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            side: const BorderSide(
              color: AppColors.border,
              width: AppSpacing.cardBorderWidth,
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Text('Custom CardThemeData diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic U: custom ElevatedButtonTheme lifecycle',
        (tester) async {
      final theme = ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.light(
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          tertiary: AppColors.accent,
          surface: AppColors.surface,
          error: AppColors.error,
          onPrimary: Colors.white,
          onSecondary: Colors.white,
          onSurface: AppColors.textPrimary,
          onError: Colors.white,
          outline: AppColors.border,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size(
              double.infinity,
              AppSpacing.minTouchTarget,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            ),
            textStyle: AppTypography.labelBold.copyWith(
              color: Colors.white,
            ),
            elevation: 0,
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Text('Custom ElevatedButtonTheme diagnostic'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets(
        'diagnostic V: AppTheme configuration with system text styles',
        (tester) async {
      final previousUseSystemFont = AppTypography.useSystemFontForTesting;
      AppTypography.useSystemFontForTesting = true;
      addTearDown(() {
        AppTypography.useSystemFontForTesting = previousUseSystemFont;
      });

      final theme = ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.light(
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          tertiary: AppColors.accent,
          surface: AppColors.surface,
          error: AppColors.error,
          onPrimary: Colors.white,
          onSecondary: Colors.white,
          onSurface: AppColors.textPrimary,
          onError: Colors.white,
          outline: AppColors.border,
        ),
        textTheme: ThemeData.light().textTheme.copyWith(
              displaySmall: AppTypography.display,
              headlineSmall: AppTypography.screenTitle,
              titleLarge: AppTypography.appBarTitle,
              titleMedium: AppTypography.sectionTitle,
              bodyLarge: AppTypography.body,
              bodyMedium: AppTypography.secondary,
              labelLarge: AppTypography.labelBold,
            ),
        appBarTheme: AppBarTheme(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: AppTypography.appBarTitle,
          shape: const Border(
            bottom: BorderSide(
              color: AppColors.border,
              width: AppSpacing.cardBorderWidth,
            ),
          ),
        ),
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            side: const BorderSide(
              color: AppColors.border,
              width: AppSpacing.cardBorderWidth,
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size(
              double.infinity,
              AppSpacing.minTouchTarget,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            ),
            textStyle: AppTypography.labelBold.copyWith(
              color: Colors.white,
            ),
            elevation: 0,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            minimumSize: const Size(
              double.infinity,
              AppSpacing.minTouchTarget,
            ),
            side: const BorderSide(
              color: AppColors.border,
              width: AppSpacing.cardBorderWidth,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            ),
            textStyle: AppTypography.labelBold,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.surface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          hintStyle: AppTypography.secondary,
        ),
        dividerTheme: const DividerThemeData(
          color: AppColors.border,
          thickness: 1,
          space: 1,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Text('System text styles diagnostic'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('diagnostic BC: groups then forbidden admin navigation',
        (tester) async {
      await pumpInstructorApp(tester);
      await tester.pumpAndSettle();

      final groupsDestination = find.byType(NavigationDestination).at(1);
      await tester.tap(groupsDestination);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RawdatAlQuranApp)),
      );

      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets(
        'unauthenticated user is redirected to /login from any shell route',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceOverride(),
            authRepositoryProvider.overrideWithValue(
                _FakeAuthRepo(const AuthState.unauthenticated())),
            maintenanceServiceProvider.overrideWithValue(
              _FakeMaintenanceService(const MaintenanceConfig(enabled: false)),
            ),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
          tester.element(find.byType(RawdatAlQuranApp)));
      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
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

    testWidgets(
        'preserves tab internal state when switching branches and returning',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/tab1',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, navigationShell) {
              return Scaffold(
                body: navigationShell,
                bottomNavigationBar: BottomNavigationBar(
                  currentIndex: navigationShell.currentIndex,
                  onTap: (i) => navigationShell.goBranch(i),
                  items: const [
                    BottomNavigationBarItem(
                        icon: Icon(Icons.looks_one), label: 'Tab1'),
                    BottomNavigationBarItem(
                        icon: Icon(Icons.looks_two), label: 'Tab2'),
                  ],
                ),
              );
            },
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                      path: '/tab1', builder: (_, __) => const _CounterTab()),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                      path: '/tab2',
                      builder: (_, __) =>
                          const Center(child: Text('Tab2Body'))),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('count:0'), findsOneWidget);
      await tester.tap(find.text('increment'));
      await tester.pumpAndSettle();
      expect(find.text('count:1'), findsOneWidget);

      await tester.tap(find.text('Tab2'));
      await tester.pumpAndSettle();
      expect(find.text('Tab2Body'), findsOneWidget);

      await tester.tap(find.text('Tab1'));
      await tester.pumpAndSettle();
      expect(find.text('count:1'), findsOneWidget);
    });
  });
}
