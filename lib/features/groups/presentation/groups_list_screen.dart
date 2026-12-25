import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../students/presentation/students_providers.dart';
import '../domain/school_group.dart';
import 'groups_providers.dart';

/// شاشة قائمة الأفواج وفق إطارات Figma (23:2916، 23:2961، 13:2061).
class GroupsListScreen extends ConsumerWidget {
  const GroupsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    final groupsAsync = ref.watch(groupsListProvider);
    final canCreateGroup = profile?.role == UserRole.admin ||
        profile?.role == UserRole.mainSupervisor;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.screenMargin,
            AppSpacing.screenMargin,
            AppSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text('أفواج المدرسة', style: AppTypography.screenTitle),
              ),
              groupsAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
                data: (groups) => Text(
                  '${groups.length} فوج',
                  style: AppTypography.secondary,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: groupsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.screenMargin),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline,
                        size: 48, color: AppColors.error),
                    const SizedBox(height: AppSpacing.sm),
                    Text('تعذر تحميل قائمة الأفواج.',
                        style: AppTypography.body),
                    const SizedBox(height: AppSpacing.md),
                    ElevatedButton(
                      onPressed: () => ref.invalidate(groupsListProvider),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            ),
            data: (groups) {
              if (groups.isEmpty) {
                return Center(
                  child: Text('لا توجد أفواج متاحة حالياً.',
                      style: AppTypography.secondary),
                );
              }
              final hasCached = groups.any((g) => g.isFromCache);
              final basePath =
                  profile != null ? AppRoutes.homeForRole(profile.role) : '';

              return ListView(
                padding: const EdgeInsets.all(AppSpacing.screenMargin),
                children: [
                  if (hasCached)
                    Container(
                      margin: const EdgeInsets.only(bottom: AppSpacing.md),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.1),
                        borderRadius:
                            BorderRadius.circular(AppSpacing.cardRadius),
                        border: Border.all(color: AppColors.warning),
                      ),
                      child: Text(
                        'يتم عرض الأفواج من النسخة المحفوظة محلياً (دون اتصال).',
                        style: AppTypography.secondary
                            .copyWith(color: AppColors.warning),
                      ),
                    ),
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < groups.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _GroupTile(
                            group: groups[i],
                            onTap: () =>
                                context.go('$basePath/groups/${groups[i].id}'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (canCreateGroup)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenMargin),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    final basePath = profile != null
                        ? AppRoutes.homeForRole(profile.role)
                        : '';
                    context.go('$basePath/groups/create');
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('إنشاء فوج'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GroupTile extends ConsumerWidget {
  const _GroupTile({
    required this.group,
    required this.onTap,
  });

  final SchoolGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studentsAsync = ref.watch(studentsForGroupProvider(group.id));
    final instructorsAsync = ref.watch(groupInstructorsProvider(group.id));
    final supervisorsAsync = ref.watch(secondarySupervisorsProvider);
    final supervisorName = supervisorsAsync.valueOrNull
        ?.where((s) => s.id == group.secondarySupervisorId)
        .map((s) => s.fullName)
        .firstOrNull;
    final studentsCount = studentsAsync.valueOrNull?.length;
    final instructorsCount = instructorsAsync.valueOrNull?.length;
    final subtitle = [
      if (supervisorName != null) 'المشرف: $supervisorName',
      if (studentsCount != null) 'الطلبة: $studentsCount',
      if (instructorsCount != null) 'المؤطرون: $instructorsCount',
    ].join(' · ');

    return ListTile(
      leading: const Icon(Icons.groups_outlined, color: AppColors.primary),
      title: Text(group.name, style: AppTypography.bodyMedium),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_left),
      onTap: onTap,
    );
  }
}
