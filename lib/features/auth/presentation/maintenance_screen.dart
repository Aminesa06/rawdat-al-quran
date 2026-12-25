import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/services/maintenance_service.dart';
import '../domain/auth_state.dart';
import '../domain/user_profile.dart';
import 'auth_controller.dart';

/// شاشة وضع الصيانة وفق إطار Figma 11:2008 (العاملون) و11:2033 (الأدمن).
class MaintenanceScreen extends ConsumerWidget {
  const MaintenanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maintenance = ref.watch(maintenanceConfigProvider);
    final authState = ref.watch(authControllerProvider);
    final isAuthenticated = authState.status == AuthStatus.authenticated;
    final isOnlineAdmin = !authState.isOfflineSession &&
        authState.profile?.role == UserRole.admin;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screenMargin),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.engineering_rounded,
                      size: 56,
                      color: AppColors.warning,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'التطبيق في وضع الصيانة',
                      style: AppTypography.screenTitle,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      maintenance.message.isNotEmpty
                          ? maintenance.message
                          : 'نقوم حالياً بأعمال صيانة لتحسين الخدمة. يرجى المحاولة لاحقاً.',
                      style: AppTypography.body,
                      textAlign: TextAlign.center,
                    ),
                    if (maintenance.expectedReturn != null &&
                        maintenance.expectedReturn!.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'الوقت المتوقع للعودة: ${maintenance.expectedReturn}',
                        style: AppTypography.secondary,
                        textAlign: TextAlign.center,
                      ),
                    ],
                    if (isOnlineAdmin) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'يمكنك بصفتك الأدمن المتابعة إلى أدوات الإدارة.',
                        style: AppTypography.secondary,
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (isAuthenticated)
                      TextButton(
                        onPressed: () => ref
                            .read(authControllerProvider.notifier)
                            .signOut(),
                        child: const Text('تسجيل الخروج'),
                      )
                    else
                      FilledButton(
                        onPressed: () => context.go('/login'),
                        child: const Text('دخول الإدارة'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
