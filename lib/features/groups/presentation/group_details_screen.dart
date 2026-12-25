import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../attendance/application/attendance_providers.dart';
import '../../attendance/data/student_qr_cards_pdf_service.dart';
import '../../attendance/data/supabase_attendance_repository.dart';
import '../../reports/presentation/group_statistics_view.dart';
import '../../schedules/presentation/weekly_schedule_screen.dart';
import '../../students/presentation/students_providers.dart';
import '../../staff/data/supabase_staff_repository.dart';
import '../../staff/presentation/staff_providers.dart';
import '../data/supabase_groups_repository.dart';
import '../data/group_student_list_pdf_service.dart';
import '../domain/group_instructor.dart';
import 'groups_providers.dart';

/// شاشة تفاصيل الفوج بتبويباتها الأربعة وفق تصميم Figma (23:3006..23:3069).
class GroupDetailsScreen extends ConsumerWidget {
  const GroupDetailsScreen({
    required this.groupId,
    super.key,
  });

  final String groupId;

  Future<void> _printStudentList(
    BuildContext context,
    WidgetRef ref,
    String groupName,
  ) async {
    try {
      final students = await ref.read(studentsForGroupProvider(groupId).future);
      if (students.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('لا توجد طلبة لطباعة قائمتهم.')),
          );
        }
        return;
      }
      final bytes = await GroupStudentListPdfService().generate(
        groupName: groupName,
        students: students,
      );
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (error, stackTrace) {
      debugPrint('Group student-list PDF failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إنشاء قائمة الطلبة للطباعة.')),
        );
      }
    }
  }

  Future<void> _printQrCards(
    BuildContext context,
    WidgetRef ref,
    UserProfile actor,
    String groupName,
  ) async {
    try {
      final repository = ref.read(attendanceRepositoryProvider);
      if (repository is! SupabaseAttendanceRepository) {
        throw StateError(
            'QR printing requires the Supabase attendance repository.');
      }
      final students = await ref.read(studentsForGroupProvider(groupId).future);
      if (students.isEmpty) {
        throw StateError('There are no students in this group.');
      }
      final cards = <StudentQrCardData>[];
      for (final student in students) {
        final token = await repository.issueStudentQrToken(
          actor: actor,
          studentId: student.id,
        );
        cards.add(StudentQrCardData(student: student, token: token));
      }
      final bytes = await StudentQrCardsPdfService().generate(
        groupName: groupName,
        cards: cards,
      );
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (error, stackTrace) {
      debugPrint('Group QR cards PDF failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إنشاء بطاقات QR للطلبة.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(groupsListProvider);

    return groupsAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, __) => Scaffold(
        appBar: AppBar(title: const Text('تفاصيل الفوج')),
        body: const Center(child: Text('تعذر تحميل بيانات الفوج.')),
      ),
      data: (groups) {
        final match = groups.where((g) => g.id == groupId).toList();
        if (match.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('تفاصيل الفوج')),
            body: const Center(
              child:
                  Text('لا تملك صلاحية الوصول إلى هذا الفوج أو أنه غير موجود.'),
            ),
          );
        }

        final group = match.first;
        final role = ref.watch(authControllerProvider).profile?.role;
        final canEdit =
            role == UserRole.admin || role == UserRole.mainSupervisor;
        final canAddStudent = role == UserRole.admin ||
            role == UserRole.mainSupervisor ||
            role == UserRole.secondarySupervisor;
        final canPrintQr =
            role == UserRole.admin || role == UserRole.mainSupervisor;
        final actor = ref.watch(authControllerProvider).profile;
        final basePath = role != null ? AppRoutes.homeForRole(role) : '';

        return DefaultTabController(
          length: 4,
          child: Scaffold(
            appBar: AppBar(
              title: Text(group.name),
              actions: [
                if (canPrintQr && actor != null)
                  IconButton(
                    tooltip: 'طباعة QR للطلبة',
                    icon: const Icon(Icons.qr_code_2_outlined),
                    onPressed: () =>
                        _printQrCards(context, ref, actor, group.name),
                  ),
                IconButton(
                  tooltip: 'طباعة القائمة',
                  icon: const Icon(Icons.print_outlined),
                  onPressed: () => _printStudentList(context, ref, group.name),
                ),
                if (canEdit)
                  IconButton(
                    tooltip: 'تعديل الفوج',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () =>
                        context.go('$basePath/groups/${group.id}/edit'),
                  ),
                if (canAddStudent)
                  IconButton(
                    tooltip: 'إضافة طالب',
                    icon: const Icon(Icons.person_add_alt_1),
                    onPressed: () => context.go(
                      '$basePath/students/create?groupId=${group.id}',
                    ),
                  ),
              ],
              bottom: const TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: 'الطلبة'),
                  Tab(text: 'المؤطّرون'),
                  Tab(text: 'البرنامج'),
                  Tab(text: 'الإحصاءات'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _GroupStudentsTab(groupId: group.id),
                _InstructorsTab(groupId: group.id),
                WeeklyScheduleScreen(initialGroupId: group.id),
                GroupStatisticsView(groupId: group.id),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GroupStudentsTab extends ConsumerWidget {
  const _GroupStudentsTab({required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studentsAsync = ref.watch(studentsForGroupProvider(groupId));
    return studentsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Text('تعذر تحميل طلبة الفوج.', style: AppTypography.body),
      ),
      data: (students) {
        final role = ref.watch(authControllerProvider).profile?.role;
        final basePath = role != null ? AppRoutes.homeForRole(role) : '';
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin,
                AppSpacing.sm,
                AppSpacing.screenMargin,
                AppSpacing.xs,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('${students.length} طالب',
                    style: AppTypography.secondary),
              ),
            ),
            Expanded(
              child: students.isEmpty
                  ? Center(
                      child: Text('لا يوجد طلبة في هذا الفوج حالياً.',
                          style: AppTypography.secondary),
                    )
                  : Card(
                      margin: const EdgeInsets.all(AppSpacing.screenMargin),
                      child: ListView.separated(
                        itemCount: students.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final student = students[index];
                          return ListTile(
                            onTap: role == null
                                ? null
                                : () => context
                                    .go('$basePath/students/${student.id}'),
                            title: Text(student.fullName,
                                style: AppTypography.bodyMedium),
                            subtitle: Text(student.studentCode,
                                style: AppTypography.secondary),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(student.isActive ? 'نشط' : 'غير نشط',
                                    style: AppTypography.secondary),
                                const Icon(Icons.chevron_left),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _InstructorsTab extends ConsumerWidget {
  const _InstructorsTab({required this.groupId});

  final String groupId;

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    GroupInstructorDetail item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إزالة المؤطّر'),
        content: Text('هل تريد إزالة إسناد ${item.fullName} من هذا الفوج؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('إزالة'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    try {
      await ref.read(groupsRepositoryProvider).removeInstructor(
            groupId: groupId,
            instructorId: item.instructorId,
          );
      ref.invalidate(groupInstructorsProvider(groupId));
      ref.invalidate(assignedGroupsProvider);
    } on OfflineOperationException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر إزالة إسناد المؤطّر.')),
      );
    }
  }

  Future<void> _editInstructorName(
    BuildContext context,
    WidgetRef ref,
    GroupInstructorDetail item,
  ) async {
    final controller = TextEditingController(text: item.fullName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل اسم المؤطر'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'الاسم الكامل'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    try {
      await ref.read(staffRepositoryProvider).updateInstructorName(
            instructorId: item.instructorId,
            fullName: name,
          );
      ref.invalidate(groupInstructorsProvider(groupId));
    } on StaffOfflineException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on StaffAuthorizationException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on StaffValidationException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on StaffRemoteException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final instructorsAsync = ref.watch(groupInstructorsProvider(groupId));
    final role = ref.watch(authControllerProvider).profile?.role;
    final canManageInstructors = role == UserRole.admin ||
        role == UserRole.mainSupervisor ||
        role == UserRole.secondarySupervisor;
    final basePath = role != null ? AppRoutes.homeForRole(role) : '';

    return Column(
      children: [
        Expanded(
          child: instructorsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Center(
              child:
                  Text('تعذر تحميل قائمة المؤطرين.', style: AppTypography.body),
            ),
            data: (instructors) {
              if (instructors.isEmpty) {
                return Center(
                  child: Text(
                    'لا يوجد مؤطرون مسندون لهذا الفوج حالياً.',
                    style: AppTypography.secondary,
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(AppSpacing.screenMargin),
                itemCount: instructors.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  final item = instructors[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.person_outline,
                          color: AppColors.secondary),
                      title:
                          Text(item.fullName, style: AppTypography.bodyMedium),
                      subtitle: Text(item.roleType.labelAr,
                          style: AppTypography.secondary),
                      trailing: canManageInstructors
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (role == UserRole.secondarySupervisor)
                                  IconButton(
                                    tooltip: 'تعديل الاسم',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () =>
                                        _editInstructorName(context, ref, item),
                                  ),
                                IconButton(
                                  tooltip: 'إزالة الإسناد',
                                  icon: const Icon(Icons.person_remove_outlined,
                                      color: AppColors.error),
                                  onPressed: () =>
                                      _confirmRemove(context, ref, item),
                                ),
                              ],
                            )
                          : null,
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (canManageInstructors)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.screenMargin),
            child: ElevatedButton.icon(
              onPressed: () =>
                  context.go('$basePath/groups/$groupId/assign-instructor'),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('إسناد مؤطّر'),
            ),
          ),
      ],
    );
  }
}
