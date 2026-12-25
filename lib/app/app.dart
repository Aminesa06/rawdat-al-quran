import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import '../core/constants/app_constants.dart';
import '../core/sync/application/sync_lifecycle_service.dart';
import '../core/services/seasonal_logo_service.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/domain/auth_state.dart';
import '../core/services/app_update_service.dart';

class RawdatAlQuranApp extends ConsumerStatefulWidget {
  const RawdatAlQuranApp({super.key});

  @override
  ConsumerState<RawdatAlQuranApp> createState() => _RawdatAlQuranAppState();
}

class _RawdatAlQuranAppState extends ConsumerState<RawdatAlQuranApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      ref.read(seasonalLogoProvider.notifier).applyCurrentIcon();
      return;
    }
    if (state == AppLifecycleState.resumed &&
        ref.read(authControllerProvider).status == AuthStatus.authenticated) {
      ref.read(seasonalLogoProvider.notifier).refreshForAuthenticatedUser();
      ref.read(appUpdateProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    ref.listen<AuthState>(authControllerProvider, (_, next) {
      if (next.status == AuthStatus.authenticated) {
        ref.read(appUpdateProvider.notifier).refresh();
      }
    });
    ref.watch(syncLifecycleServiceProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConstants.schoolName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      themeMode: ThemeMode.light,
      locale: const Locale('ar', 'DZ'),
      supportedLocales: const [Locale('ar', 'DZ'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    );
  }
}
