import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../groups/presentation/groups_providers.dart';

/// شاشة «حسابي» وفق تصميم Figma (53:502). للعرض فقط دون تعديل البيانات.
class MyAccountScreen extends ConsumerWidget {
  const MyAccountScreen({super.key});

  String _roleLabel(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return 'أدمن';
      case UserRole.mainSupervisor:
        return 'مشرف رئيسي';
      case UserRole.secondarySupervisor:
        return 'مشرف ثانوي';
      case UserRole.instructor:
        return 'مؤطّر';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    if (profile == null) {
      return const Center(child: Text('لا توجد بيانات حساب'));
    }

    final basePath = AppRoutes.homeForRole(profile.role);
    final showAssignedGroups = profile.role == UserRole.secondarySupervisor ||
        profile.role == UserRole.instructor;
    final assignedGroupsAsync = showAssignedGroups
        ? ref.watch(assignedGroupsProvider)
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _InfoRow(label: 'الاسم الكامل', value: profile.fullName),
                  const Divider(height: AppSpacing.lg),
                  _InfoRow(label: 'اسم المستخدم', value: profile.username),
                  const Divider(height: AppSpacing.lg),
                  _InfoRow(label: 'الدور', value: _roleLabel(profile.role)),
                  const Divider(height: AppSpacing.lg),
                  _InfoRow(
                    label: 'حالة الحساب',
                    value: profile.isActive ? 'نشط' : 'موقوف',
                    valueColor: profile.isActive ? AppColors.success : AppColors.error,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (showAssignedGroups && assignedGroupsAsync != null) ...[
            Text('الأفواج المسندة', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            Card(
              child: assignedGroupsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, __) => Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    'تعذر تحميل الأفواج المسندة.',
                    style: AppTypography.secondary.copyWith(color: AppColors.error),
                  ),
                ),
                data: (groups) {
                  if (groups.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text('لا توجد أفواج مسندة حالياً.', style: AppTypography.secondary),
                    );
                  }
                  return Column(
                    children: groups
                        .map(
                          (g) => ListTile(
                            leading: const Icon(Icons.groups_outlined, color: AppColors.secondary),
                            title: Text(g.name, style: AppTypography.bodyMedium),
                            subtitle: Text(
                              g.isFromCache ? '${g.gender.labelAr} · نسخة محلية' : g.gender.labelAr,
                              style: AppTypography.secondary,
                            ),
                          ),
                        )
                        .toList(growable: false),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          ElevatedButton.icon(
            onPressed: () => context.go('$basePath/more/change-password'),
            icon: const Icon(Icons.lock_reset),
            label: const Text('تغيير كلمة المرور'),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: AppTypography.secondary),
        Text(
          value,
          style: AppTypography.bodyBold.copyWith(color: valueColor ?? AppColors.textPrimary),
        ),
      ],
    );
  }
}
