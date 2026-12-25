import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/supabase_provider.dart';

/// شاشة التأسيس للمرحلة الأولى (تتحقق من الهوية، RTL، والألوان والخطوط والربط).
class FoundationScreen extends ConsumerWidget {
  const FoundationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSupabaseConfigured = ref.watch(isSupabaseConfiguredProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.schoolName),
      ),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(AppConstants.schoolName, style: AppTypography.screenTitle),
                    const SizedBox(height: AppSpacing.xs),
                    Text(AppConstants.schoolSubtitle, style: AppTypography.secondary),
                    const SizedBox(height: AppSpacing.sm),
                    Text(AppConstants.dedication, style: AppTypography.label),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    Icon(
                      isSupabaseConfigured ? Icons.check_circle : Icons.info_outline,
                      color: isSupabaseConfigured ? AppColors.success : AppColors.warning,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        isSupabaseConfigured
                            ? 'Supabase مهيأ ومتصل بالمشروع'
                            : 'بانتظار تمرير SUPABASE_URL و SUPABASE_ANON_KEY عند التشغيل',
                        style: AppTypography.body,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
