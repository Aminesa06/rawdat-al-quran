import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/maintenance_service.dart';
import '../../../core/services/seasonal_logo_service.dart';
import '../../../core/services/app_update_service.dart';
import '../domain/auth_state.dart';
import '../domain/user_profile.dart';
import 'auth_controller.dart';

enum SplashNextDestination {
  loading,
  maintenance,
  login,
  home,
}

class SplashDecision {
  const SplashDecision(this.destination, {this.warningMessage});

  final SplashNextDestination destination;
  final String? warningMessage;
}

/// دالة حسم وجهة Splash وفق سياسة الصيانة والعمل دون اتصال (قابلة للاختبار المباشر).
SplashDecision resolveSplashDestination({
  required AuthState authState,
  required MaintenanceConfig maintenance,
}) {
  final bool isAuthenticated = authState.status == AuthStatus.authenticated;
  final bool isOnlineAdmin = isAuthenticated &&
      !authState.isOfflineSession &&
      authState.profile?.role == UserRole.admin;

  if (isAuthenticated && maintenance.enabled && !isOnlineAdmin) {
    return const SplashDecision(SplashNextDestination.maintenance);
  }

  if (isAuthenticated) {
    if (!maintenance.isKnown) {
      return const SplashDecision(
        SplashNextDestination.home,
        warningMessage:
            'تعذر التحقق من وضع الصيانة؛ يتم العمل دون اتصال بصلاحيات محدودة حتى عودة الاتصال.',
      );
    }
    return const SplashDecision(SplashNextDestination.home);
  }

  if (!maintenance.isKnown) {
    return const SplashDecision(
      SplashNextDestination.login,
      warningMessage: 'لا يوجد اتصال بالإنترنت لتسجيل الدخول.',
    );
  }

  return const SplashDecision(SplashNextDestination.login);
}

/// الشاشة الافتتاحية (Splash) وفق إطار Figma 4:603 (بدء التطبيق).
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  SplashNextDestination _nextDestination = SplashNextDestination.loading;
  String? _warningMessage;

  @override
  void initState() {
    super.initState();
    ref.read(seasonalLogoProvider.notifier).loadCached();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    // Capture provider objects while the widget is alive. The router can
    // dispose SplashScreen as soon as restoreSession changes AuthState.
    final authController = ref.read(authControllerProvider.notifier);
    final maintenanceService = ref.read(maintenanceServiceProvider);
    final maintenanceNotifier = ref.read(maintenanceConfigProvider.notifier);
    final seasonalLogo = ref.read(seasonalLogoProvider.notifier);
    final appUpdate = ref.read(appUpdateProvider.notifier);

    await appUpdate.refresh();
    await authController.restoreSession();
    final authState = authController.currentState;
    final maintenance = await maintenanceService.fetchMaintenanceStatus();
    maintenanceNotifier.state = maintenance;
    if (authController.currentState.status == AuthStatus.authenticated) {
      unawaited(seasonalLogo.refreshForAuthenticatedUser());
    }

    if (!mounted) return;

    final decision = resolveSplashDestination(
      authState: authState,
      maintenance: maintenance,
    );
    setState(() {
      _nextDestination = decision.destination;
      _warningMessage = decision.warningMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    final logo = ref.watch(seasonalLogoProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: AppSpacing.screenMargin),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // حامل الشعار الرسمي (176 × 176 وفق Figma 4:603)
                Container(
                  width: 176,
                  height: 176,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.surface,
                    border: Border.all(color: AppColors.border, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: ClipOval(
                    child: Image.asset(
                      logo.assetPath,
                      width: 176,
                      height: 176,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  AppConstants.schoolName,
                  style: AppTypography.display,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  AppConstants.schoolSubtitle,
                  style: AppTypography.body
                      .copyWith(color: AppColors.textSecondary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Container(
                  width: 56,
                  height: 1,
                  color: AppColors.border,
                ),
                const SizedBox(height: 20),
                Text(
                  AppConstants.dedication,
                  style:
                      AppTypography.label.copyWith(color: AppColors.secondary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Text(
                  _warningMessage ??
                      (_nextDestination == SplashNextDestination.loading
                          ? 'جارٍ فتح التطبيق…'
                          : 'تم التحقق من الجلسة'),
                  style: _warningMessage != null
                      ? AppTypography.secondary
                          .copyWith(color: AppColors.warning)
                      : AppTypography.secondary,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
