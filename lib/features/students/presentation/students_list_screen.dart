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
import '../domain/student.dart';
import 'students_providers.dart';

/// شاشة قائمة الطلبة والبحث والتصفية وفق إطارات Figma (23:2445، 23:2490، 23:2535).
class StudentsListScreen extends ConsumerStatefulWidget {
  const StudentsListScreen({super.key});

  @override
  ConsumerState<StudentsListScreen> createState() => _StudentsListScreenState();
}

class _StudentsListScreenState extends ConsumerState<StudentsListScreen> {
  late final TextEditingController _searchController;
  bool _showFilters = true;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(studentsSearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    if (profile == null || profile.role == UserRole.instructor) {
      return const Center(
        child: Text('لا تملك صلاحية عرض قائمة طلبة المدرسة.'),
      );
    }

    final studentsAsync = ref.watch(studentsListProvider);
    final groupsAsync = ref.watch(groupsListProvider);
    final selectedGroupId = ref.watch(studentsGroupFilterProvider);
    final selectedActive = ref.watch(studentsActiveFilterProvider);

    final canAddStudent = profile.role == UserRole.admin ||
        profile.role == UserRole.mainSupervisor ||
        profile.role == UserRole.secondarySupervisor;

    final groupNames = <String, String>{};
    groupsAsync.whenData((groups) {
      for (final g in groups) {
        groupNames[g.id] = g.name;
      }
    });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.screenMargin,
            AppSpacing.screenMargin,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'سجل الطلبة',
                      style: AppTypography.screenTitle,
                    ),
                  ),
                  studentsAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                    data: (students) => Text(
                      '${students.length} طالب',
                      style: AppTypography.secondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => _showFilters = !_showFilters),
                    icon: const Icon(Icons.filter_list_outlined),
                    label: const Text('تصفية'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final basePath = AppRoutes.homeForRole(profile.role);
                      context.go('$basePath/more/student-csv');
                    },
                    icon: const Icon(Icons.upload_file_outlined),
                    label: const Text('استيراد'),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  OutlinedButton.icon(
                    onPressed: () {
                      final basePath = AppRoutes.homeForRole(profile.role);
                      context.go('$basePath/more/student-csv');
                    },
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('تصدير'),
                  ),
                ],
              ),
              TextField(
                controller: _searchController,
                onChanged: (val) =>
                    ref.read(studentsSearchQueryProvider.notifier).state = val,
                decoration: InputDecoration(
                  hintText: 'الاسم أو رقم الطالب',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(studentsSearchQueryProvider.notifier)
                                .state = '';
                          },
                        )
                      : null,
                ),
              ),
              if (_showFilters) ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: groupsAsync.when(
                        loading: () => const SizedBox(height: 48),
                        error: (_, __) => const SizedBox.shrink(),
                        data: (groups) {
                          return DropdownButtonFormField<String?>(
                            initialValue: selectedGroupId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('جميع الأفواج'),
                              ),
                              ...groups.map(
                                (g) => DropdownMenuItem<String?>(
                                  value: g.id,
                                  child: Text(g.name,
                                      overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ],
                            onChanged: (val) => ref
                                .read(studentsGroupFilterProvider.notifier)
                                .state = val,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: DropdownButtonFormField<bool?>(
                        initialValue: selectedActive,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        items: const [
                          DropdownMenuItem<bool?>(
                              value: null, child: Text('الكل')),
                          DropdownMenuItem<bool?>(
                              value: true, child: Text('نشط')),
                          DropdownMenuItem<bool?>(
                              value: false, child: Text('غير نشط')),
                        ],
                        onChanged: (val) => ref
                            .read(studentsActiveFilterProvider.notifier)
                            .state = val,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: studentsAsync.when(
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
                    Text('تعذر تحميل قائمة الطلبة.', style: AppTypography.body),
                    const SizedBox(height: AppSpacing.md),
                    ElevatedButton(
                      onPressed: () => ref.invalidate(studentsListProvider),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            ),
            data: (students) {
              if (students.isEmpty) {
                return Center(
                  child:
                      Text('لا نتائج مطابقة.', style: AppTypography.secondary),
                );
              }
              final hasCached = students.any((s) => s.isFromCache);
              return Column(
                children: [
                  if (hasCached)
                    Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.screenMargin,
                        vertical: AppSpacing.xs,
                      ),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.1),
                        borderRadius:
                            BorderRadius.circular(AppSpacing.cardRadius),
                        border: Border.all(color: AppColors.warning),
                      ),
                      child: Text(
                        'يتم عرض الطلبة من النسخة المحفوظة محلياً (دون اتصال).',
                        style: AppTypography.secondary
                            .copyWith(color: AppColors.warning),
                      ),
                    ),
                  Expanded(
                    child: Card(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.screenMargin),
                        itemCount: students.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final student = students[index];
                          final groupName = groupNames[student.groupId] ?? '';
                          final basePath = AppRoutes.homeForRole(profile.role);
                          return _StudentCard(
                            student: student,
                            groupName: groupName,
                            onTap: () =>
                                context.go('$basePath/students/${student.id}'),
                          );
                        },
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (canAddStudent)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenMargin),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    final basePath = AppRoutes.homeForRole(profile.role);
                    context.go('$basePath/students/create');
                  },
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('إضافة طالب'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StudentCard extends StatelessWidget {
  const _StudentCard({
    required this.student,
    required this.groupName,
    required this.onTap,
  });

  final Student student;
  final String groupName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[
      if (groupName.isNotEmpty) groupName,
      student.studentCode,
    ];

    return ListTile(
      onTap: onTap,
      title: Text(student.fullName, style: AppTypography.bodyMedium),
      subtitle: Text(subtitleParts.join(' · '), style: AppTypography.secondary),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: (student.isActive ? AppColors.success : AppColors.warning)
              .withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          student.isActive ? 'نشط' : 'غير نشط',
          style: AppTypography.label.copyWith(
            color: student.isActive ? AppColors.success : AppColors.warning,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
