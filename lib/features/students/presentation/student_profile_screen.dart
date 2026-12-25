import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../attendance/application/attendance_providers.dart';
import '../../attendance/data/student_qr_cards_pdf_service.dart';
import '../../attendance/data/supabase_attendance_repository.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../../groups/domain/school_group.dart';
import '../../groups/presentation/groups_providers.dart';
import '../../memorization/application/memorization_providers.dart';
import '../../memorization/data/quran_warsh_service.dart';
import '../../memorization/domain/memorization_progress_service.dart';
import '../../ratings/application/ratings_providers.dart';
import '../data/supabase_students_repository.dart';
import '../domain/student.dart';
import '../domain/student_note.dart';
import 'students_providers.dart';

/// شاشة ملف الطالب وتفاصيله وفق إطارات Figma (23:2664، 23:2685، 23:3453، 13:2761).
class StudentProfileScreen extends ConsumerWidget {
  const StudentProfileScreen({
    required this.studentId,
    super.key,
  });

  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    final studentsAsync = ref.watch(studentsListProvider);
    final groupsAsync = ref.watch(groupsListProvider);

    return studentsAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('ملف الطالب')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, __) => Scaffold(
        appBar: AppBar(title: const Text('ملف الطالب')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: AppSpacing.sm),
              Text('تعذر تحميل ملف الطالب.', style: AppTypography.body),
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
        final match = students.where((s) => s.id == studentId).toList();
        if (match.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('ملف الطالب')),
            body: const Center(
              child: Text(
                  'لا تملك صلاحية الوصول إلى هذا الطالب أو أنه غير موجود.'),
            ),
          );
        }

        final student = match.first;
        final role = profile?.role;
        final canEdit = role == UserRole.admin ||
            role == UserRole.mainSupervisor ||
            role == UserRole.secondarySupervisor;
        final canTransfer = role == UserRole.admin ||
            role == UserRole.mainSupervisor ||
            role == UserRole.secondarySupervisor;
        final canViewHistory =
            role == UserRole.admin || role == UserRole.mainSupervisor;
        final canPrintQr =
            role == UserRole.admin || role == UserRole.mainSupervisor;
        final basePath = role != null ? AppRoutes.homeForRole(role) : '';

        var groupName = 'غير محدد';
        var imamName = 'المشرف الرئيسي';
        List<SchoolGroup> availableGroups = const [];
        groupsAsync.whenData((groups) {
          availableGroups = groups;
          final gMatch = groups.where((g) => g.id == student.groupId).toList();
          if (gMatch.isNotEmpty) {
            groupName = gMatch.first.name;
            if (gMatch.first.secondarySupervisorId != null) {
              imamName = 'المشرف الثانوي للفوج';
            }
          }
        });

        final targetGroups = availableGroups.where((g) {
          if (g.id == student.groupId) return false;
          if (role == UserRole.secondarySupervisor) {
            return g.secondarySupervisorId == profile?.id;
          }
          return true;
        }).toList(growable: false);

        return Scaffold(
          appBar: AppBar(
            title: Text(student.fullName),
            actions: [
              if (canPrintQr && profile != null)
                IconButton(
                  tooltip: 'طباعة QR',
                  icon: const Icon(Icons.qr_code_2_outlined),
                  onPressed: () => _printStudentQr(
                    context: context,
                    ref: ref,
                    actor: profile,
                    student: student,
                    groupName: groupName,
                  ),
                ),
              if (canEdit)
                IconButton(
                  tooltip: 'تعديل بيانات الطالب',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () =>
                      context.go('$basePath/students/${student.id}/edit'),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.screenMargin),
            children: [
              _BasicInfoCard(
                student: student,
                groupName: groupName,
                imamName: imamName,
              ),
              if (canTransfer && profile != null) ...[
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  onPressed: targetGroups.isEmpty
                      ? null
                      : () => _showTransferDialog(
                            context: context,
                            ref: ref,
                            actor: profile,
                            student: student,
                            targetGroups: targetGroups,
                          ),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('نقل الطالب'),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: () => _showToggleActiveDialog(
                    context: context,
                    ref: ref,
                    actor: profile,
                    student: student,
                  ),
                  icon: Icon(
                    student.isActive
                        ? Icons.person_off_outlined
                        : Icons.person_outline,
                  ),
                  label: Text(
                    student.isActive ? 'تعطيل الطالب' : 'إعادة تفعيل الطالب',
                  ),
                ),
              ],
              if (role == UserRole.admin && profile != null) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  onPressed: () => _showDeletePermanentlyDialog(
                    context: context,
                    ref: ref,
                    actor: profile,
                    student: student,
                  ),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const Text('حذف الطالب نهائياً'),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _TransfersSection(studentId: student.id),
              if (canViewHistory) ...[
                const SizedBox(height: AppSpacing.md),
                _HistorySection(studentId: student.id),
              ],
              const SizedBox(height: AppSpacing.md),
              _QuranProgressSection(studentId: student.id),
              const SizedBox(height: AppSpacing.md),
              _MemorizationSection(studentId: student.id),
              const SizedBox(height: AppSpacing.md),
              _RatingsSection(studentId: student.id),
              const SizedBox(height: AppSpacing.md),
              _NotesSection(studentId: student.id),
              const SizedBox(height: AppSpacing.md),
              const _FutureModulesCard(),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showTransferDialog({
    required BuildContext context,
    required WidgetRef ref,
    required UserProfile actor,
    required Student student,
    required List<SchoolGroup> targetGroups,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _TransferStudentDialog(
        actor: actor,
        student: student,
        targetGroups: targetGroups,
        onSuccess: () {
          ref.invalidate(studentsListProvider);
          ref.invalidate(studentsForGroupProvider);
          ref.invalidate(studentTransfersProvider(student.id));
          ref.invalidate(studentHistoryProvider(student.id));
        },
      ),
    );
  }

  Future<void> _printStudentQr({
    required BuildContext context,
    required WidgetRef ref,
    required UserProfile actor,
    required Student student,
    required String groupName,
  }) async {
    try {
      final repository = ref.read(attendanceRepositoryProvider);
      if (repository is! SupabaseAttendanceRepository) {
        throw StateError(
            'QR printing requires the Supabase attendance repository.');
      }
      final token = await repository.issueStudentQrToken(
        actor: actor,
        studentId: student.id,
      );
      final bytes = await StudentQrCardsPdfService().generate(
        groupName: groupName,
        cards: [StudentQrCardData(student: student, token: token)],
      );
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (error, stackTrace) {
      debugPrint('Student QR PDF failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إنشاء بطاقة QR للطالب.')),
        );
      }
    }
  }
}

class _TransferStudentDialog extends ConsumerStatefulWidget {
  const _TransferStudentDialog({
    required this.actor,
    required this.student,
    required this.targetGroups,
    required this.onSuccess,
  });

  final UserProfile actor;
  final Student student;
  final List<SchoolGroup> targetGroups;
  final VoidCallback onSuccess;

  @override
  ConsumerState<_TransferStudentDialog> createState() =>
      _TransferStudentDialogState();
}

class _TransferStudentDialogState
    extends ConsumerState<_TransferStudentDialog> {
  String? _selectedGroupId;
  final _notesController = TextEditingController();
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.targetGroups.isNotEmpty) {
      _selectedGroupId = widget.targetGroups.first.id;
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _confirmTransfer() async {
    if (_isSubmitting || _selectedGroupId == null) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(studentsRepositoryProvider).transferStudent(
            actor: widget.actor,
            studentId: widget.student.id,
            toGroupId: _selectedGroupId!,
            notes: _notesController.text.trim().isEmpty
                ? null
                : _notesController.text.trim(),
          );
      widget.onSuccess();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم نقل الطالب بنجاح.')),
      );
    } on OfflineOperationException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } on UnauthorizedStudentActionException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'تعذر نقل الطالب. يرجى المحاولة لاحقاً.');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('نقل الطالب إلى فوج آخر'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
                  border: Border.all(color: AppColors.error),
                ),
                child: Text(
                  _errorMessage!,
                  style:
                      AppTypography.secondary.copyWith(color: AppColors.error),
                ),
              ),
            Text('الفوج المستهدف', style: AppTypography.label),
            const SizedBox(height: AppSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _selectedGroupId,
              isExpanded: true,
              items: widget.targetGroups
                  .map(
                    (g) => DropdownMenuItem<String>(
                      value: g.id,
                      child: Text(g.name),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _isSubmitting
                  ? null
                  : (val) => setState(() => _selectedGroupId = val),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('ملاحظة (اختيارية)', style: AppTypography.label),
            const SizedBox(height: AppSpacing.xs),
            TextField(
              controller: _notesController,
              enabled: !_isSubmitting,
              maxLines: 2,
              decoration: const InputDecoration(hintText: 'سبب النقل إن وجد'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _isSubmitting ? null : _confirmTransfer,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('تأكيد النقل'),
        ),
      ],
    );
  }
}

class _BasicInfoCard extends StatelessWidget {
  const _BasicInfoCard({
    required this.student,
    required this.groupName,
    required this.imamName,
  });

  final Student student;
  final String groupName;
  final String imamName;

  @override
  Widget build(BuildContext context) {
    final birthDateStr = student.birthDate.toIso8601String().split('T').first;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(student.fullName, style: AppTypography.sectionTitle),
                      const SizedBox(height: 2),
                      Text(student.studentCode, style: AppTypography.secondary),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (student.isActive
                            ? AppColors.success
                            : AppColors.warning)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    student.isActive ? 'نشط' : 'غير نشط',
                    style: AppTypography.label.copyWith(
                      color: student.isActive
                          ? AppColors.success
                          : AppColors.warning,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: AppSpacing.lg),
            _DetailRow(
                label: 'تاريخ الميلاد',
                value: '$birthDateStr (${student.age} سنة)'),
            const SizedBox(height: AppSpacing.sm),
            _DetailRow(label: 'الفوج', value: groupName),
            const SizedBox(height: AppSpacing.sm),
            _DetailRow(label: 'الإمام المشرف', value: imamName),
            const SizedBox(height: AppSpacing.sm),
            _DetailRow(label: 'ولي الأمر', value: student.guardianName),
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('هاتف ولي الأمر', style: AppTypography.secondary),
                if (student.guardianPhone == null ||
                    student.guardianPhone!.trim().isEmpty)
                  Text('غير مسجل', style: AppTypography.secondary)
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(student.guardianPhone!,
                          style: AppTypography.bodyBold),
                      IconButton(
                        tooltip: 'نسخ رقم الهاتف',
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: student.guardianPhone!),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم نسخ رقم الهاتف')),
                          );
                        },
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: AppTypography.secondary),
        Text(value, style: AppTypography.bodyMedium),
      ],
    );
  }
}

class _TransfersSection extends ConsumerWidget {
  const _TransfersSection({required this.studentId});

  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transfersAsync = ref.watch(studentTransfersProvider(studentId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('سجل النقل بين الأفواج', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            transfersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) {
                final isOffline = err is OfflineOperationException;
                return Column(
                  children: [
                    Text(
                      isOffline
                          ? 'سجل النقل غير متاح دون اتصال بالإنترنت.'
                          : 'تعذر تحميل سجل النقل.',
                      style: AppTypography.secondary.copyWith(
                        color: isOffline ? AppColors.warning : AppColors.error,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(studentTransfersProvider(studentId)),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                );
              },
              data: (transfers) {
                if (transfers.isEmpty) {
                  return Text('لا توجد عمليات نقل مسجلة.',
                      style: AppTypography.secondary);
                }
                return Column(
                  children: transfers
                      .map(
                        (t) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.swap_horiz,
                              color: AppColors.secondary),
                          title: Text(
                            t.transferredAt.toIso8601String().split('T').first,
                            style: AppTypography.bodyMedium,
                          ),
                          subtitle: t.notes != null && t.notes!.isNotEmpty
                              ? Text(t.notes!, style: AppTypography.secondary)
                              : null,
                        ),
                      )
                      .toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _HistorySection extends ConsumerWidget {
  const _HistorySection({required this.studentId});

  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(studentHistoryProvider(studentId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('سجل التعديلات', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            historyAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) {
                final isOffline = err is OfflineOperationException;
                return Column(
                  children: [
                    Text(
                      isOffline
                          ? 'سجل التعديلات غير متاح دون اتصال بالإنترنت.'
                          : 'تعذر تحميل سجل التعديلات.',
                      style: AppTypography.secondary.copyWith(
                        color: isOffline ? AppColors.warning : AppColors.error,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(studentHistoryProvider(studentId)),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                );
              },
              data: (entries) {
                if (entries.isEmpty) {
                  return Text('لا توجد تعديلات مسجلة.',
                      style: AppTypography.secondary);
                }
                return Column(
                  children: entries
                      .map(
                        (h) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.history,
                              color: AppColors.primary),
                          title: Text(h.changeType,
                              style: AppTypography.bodyMedium),
                          subtitle: Text(
                            h.changedAt.toIso8601String().split('T').first,
                            style: AppTypography.secondary,
                          ),
                        ),
                      )
                      .toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _RatingsSection extends ConsumerWidget {
  const _RatingsSection({required this.studentId});

  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratingsAsync = ref.watch(studentRatingsProvider(studentId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('التقييمات', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            ratingsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Column(
                children: [
                  Text(
                    'تعذر تحميل التقييمات.',
                    style: AppTypography.secondary
                        .copyWith(color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(studentRatingsProvider(studentId)),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
              data: (ratings) {
                if (ratings.isEmpty) {
                  return Text('لا توجد تقييمات مسجلة.',
                      style: AppTypography.secondary);
                }
                final ratingsCount = ratings.length;
                final totalStars =
                    ratings.fold<int>(0, (sum, r) => sum + r.stars);
                final averageStars = totalStars / ratingsCount;
                final sorted = [...ratings]..sort(
                    (a, b) => b.recordedAtDevice.compareTo(a.recordedAtDevice));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.secondary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'عدد التقييمات: $ratingsCount',
                            style: AppTypography.bodyMedium,
                          ),
                          Text(
                            'متوسط النجوم: ${averageStars.toStringAsFixed(1)} / 5',
                            style: AppTypography.bodyMedium.copyWith(
                              color: AppColors.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ...sorted.map(
                      (r) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading:
                            const Icon(Icons.star, color: AppColors.secondary),
                        title: Text(
                          '${r.stars} / 5 نجوم',
                          style: AppTypography.bodyMedium,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (r.comment != null &&
                                r.comment!.trim().isNotEmpty)
                              Text(r.comment!, style: AppTypography.bodyMedium),
                            Text(
                              r.recordedAtDevice
                                  .toIso8601String()
                                  .split('T')
                                  .first,
                              style: AppTypography.secondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NotesSection extends ConsumerWidget {
  const _NotesSection({required this.studentId});

  final String studentId;

  bool _canEditNote(UserProfile? profile, StudentNote note) {
    if (profile == null) return false;
    if (profile.role == UserRole.admin ||
        profile.role == UserRole.mainSupervisor) {
      return true;
    }
    return note.authorId == profile.id;
  }

  Future<void> _openNoteDialog({
    required BuildContext context,
    required WidgetRef ref,
    StudentNote? existing,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StudentNoteDialog(
        studentId: studentId,
        existing: existing,
      ),
    );

    if (saved == true && context.mounted) {
      ref.invalidate(studentNotesProvider(studentId));
    }
  }

  Future<void> _confirmDeleteNote({
    required BuildContext context,
    required WidgetRef ref,
    required StudentNote note,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف الملاحظة'),
          content: const Text('هل أنت متأكد من حذف هذه الملاحظة؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('تأكيد الحذف'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(studentsRepositoryProvider).deleteStudentNote(note.id);
      ref.invalidate(studentNotesProvider(studentId));
    } on OfflineOperationException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on UnauthorizedStudentActionException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حذف الملاحظة.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    final notesAsync = ref.watch(studentNotesProvider(studentId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('ملاحظات الطالب', style: AppTypography.sectionTitle),
                if (profile != null)
                  TextButton.icon(
                    onPressed: () =>
                        _openNoteDialog(context: context, ref: ref),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة ملاحظة'),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            notesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Column(
                children: [
                  Text(
                    'تعذر تحميل ملاحظات الطالب.',
                    style: AppTypography.secondary
                        .copyWith(color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(studentNotesProvider(studentId)),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
              data: (notes) {
                if (notes.isEmpty) {
                  return Text('لا توجد ملاحظات مسجلة.',
                      style: AppTypography.secondary);
                }
                return Column(
                  children: notes
                      .map(
                        (note) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.note_outlined,
                              color: AppColors.primary),
                          title: Text(note.content,
                              style: AppTypography.bodyMedium),
                          subtitle: Text(
                            note.createdAt.toIso8601String().split('T').first,
                            style: AppTypography.secondary,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_canEditNote(profile, note))
                                IconButton(
                                  tooltip: 'تعديل الملاحظة',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _openNoteDialog(
                                    context: context,
                                    ref: ref,
                                    existing: note,
                                  ),
                                ),
                              if (profile?.role == UserRole.admin)
                                IconButton(
                                  tooltip: 'حذف الملاحظة',
                                  icon: const Icon(Icons.delete_outline,
                                      color: AppColors.error),
                                  onPressed: () => _confirmDeleteNote(
                                    context: context,
                                    ref: ref,
                                    note: note,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                      .toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _StudentNoteDialog extends ConsumerStatefulWidget {
  const _StudentNoteDialog({
    required this.studentId,
    this.existing,
  });

  final String studentId;
  final StudentNote? existing;

  @override
  ConsumerState<_StudentNoteDialog> createState() => _StudentNoteDialogState();
}

class _StudentNoteDialogState extends ConsumerState<_StudentNoteDialog> {
  late final TextEditingController _controller;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.existing?.content ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _errorText = 'يرجى إدخال نص الملاحظة.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    try {
      final repo = ref.read(studentsRepositoryProvider);
      if (widget.existing == null) {
        await repo.addStudentNote(
          studentId: widget.studentId,
          content: text,
        );
      } else {
        await repo.updateStudentNote(
          noteId: widget.existing!.id,
          content: text,
        );
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on OfflineOperationException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorText = e.message;
        });
      }
    } on UnauthorizedStudentActionException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorText = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorText = 'تعذر حفظ الملاحظة. حاول مرة أخرى.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.existing == null ? 'إضافة ملاحظة' : 'تعديل ملاحظة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'محتوى الملاحظة',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _errorText!,
                  style:
                      AppTypography.secondary.copyWith(color: AppColors.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed:
                _isSubmitting ? null : () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

class _FutureModulesCard extends StatelessWidget {
  const _FutureModulesCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('السجلات التعليمية', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'سيتم عرض سجلات الحضور والتقييم العام والملاحظات بعد ربط وحداتها في المرحلة الرابعة.',
              style: AppTypography.secondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _QuranProgressSection extends ConsumerStatefulWidget {
  const _QuranProgressSection({required this.studentId});

  final String studentId;

  @override
  ConsumerState<_QuranProgressSection> createState() =>
      _QuranProgressSectionState();
}

class _QuranProgressSectionState extends ConsumerState<_QuranProgressSection> {
  late QuranWarshService _quranService;
  late Future<QuranWarshData> _quranDataFuture;

  @override
  void initState() {
    super.initState();
    _quranService = ref.read(quranWarshServiceProvider);
    _quranDataFuture = _quranService.load();
  }

  @override
  Widget build(BuildContext context) {
    final memorizationAsync =
        ref.watch(studentMemorizationProvider(widget.studentId));
    final quranService = ref.watch(quranWarshServiceProvider);
    if (!identical(_quranService, quranService)) {
      _quranService = quranService;
      _quranDataFuture = quranService.load();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('التقدم القرآني', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            memorizationAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Column(
                children: [
                  Text(
                    'تعذر تحميل التقدم القرآني.',
                    style: AppTypography.secondary
                        .copyWith(color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton(
                    onPressed: () => ref.invalidate(
                      studentMemorizationProvider(widget.studentId),
                    ),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
              data: (records) {
                return FutureBuilder<QuranWarshData>(
                  future: _quranDataFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError || !snapshot.hasData) {
                      return Text(
                        'تعذر تحميل بيانات القرآن الكريم لحساب التقدم.',
                        style: AppTypography.secondary
                            .copyWith(color: AppColors.error),
                      );
                    }

                    const progressService = MemorizationProgressService();
                    final progress = progressService.calculate(
                      records: records,
                      quranData: snapshot.data!,
                    );
                    final percentText =
                        '${progress.progressPercentage.toStringAsFixed(1)}%';

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'الآيات المحفوظة: ${progress.memorizedAyahs} من ${progress.totalAyahs}',
                              style: AppTypography.bodyMedium,
                            ),
                            Text(
                              percentText,
                              style: AppTypography.sectionTitle.copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: progress.progressRatio,
                            minHeight: 10,
                            backgroundColor:
                                AppColors.primary.withValues(alpha: 0.12),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                          ),
                        ),
                        if (records.isEmpty) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'لم يبدأ الحفظ بعد (من سورة الناس إلى سورة البقرة).',
                            style: AppTypography.secondary,
                          ),
                        ] else ...[
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            children: [
                              Text(
                                'صفحات شملها الحفظ: ${progress.memorizedPages} من ${progress.totalPages}',
                                style: AppTypography.secondary,
                              ),
                              Text(
                                'أحزاب شملها الحفظ: ${progress.memorizedHizbs}',
                                style: AppTypography.secondary,
                              ),
                              Text(
                                'أجزاء شملها الحفظ: ${progress.memorizedJuzs}',
                                style: AppTypography.secondary,
                              ),
                            ],
                          ),
                          if (progress.farthestPosition != null) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'أبعد موضع مسجّل: سورة ${progress.farthestPosition!.surahName} • آية ${progress.farthestPosition!.ayahNumber} • صفحة ${progress.farthestPosition!.pageNumber}',
                              style: AppTypography.secondary,
                            ),
                          ],
                        ],
                      ],
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MemorizationSection extends ConsumerWidget {
  const _MemorizationSection({required this.studentId});

  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memorizationAsync = ref.watch(studentMemorizationProvider(studentId));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('سجل الحفظ', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            memorizationAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Column(
                children: [
                  Text(
                    'تعذر تحميل سجل الحفظ.',
                    style: AppTypography.secondary
                        .copyWith(color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(studentMemorizationProvider(studentId)),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
              data: (records) {
                if (records.isEmpty) {
                  return Text('لا توجد سجلات حفظ مسجلة.',
                      style: AppTypography.secondary);
                }
                final sorted = [...records]..sort(
                    (a, b) => b.recordedAtDevice.compareTo(a.recordedAtDevice));
                return Column(
                  children: sorted
                      .map(
                        (r) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.menu_book_outlined,
                              color: AppColors.primary),
                          title: Text(
                            'سورة رقم ${r.surahNumber} • من الآية ${r.ayahFrom} إلى ${r.ayahTo}',
                            style: AppTypography.bodyMedium,
                          ),
                          subtitle: Text(
                            'صفحة ${r.pageNumber} • ${r.recordedAtDevice.toIso8601String().split('T').first}',
                            style: AppTypography.secondary,
                          ),
                        ),
                      )
                      .toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showToggleActiveDialog({
  required BuildContext context,
  required WidgetRef ref,
  required UserProfile actor,
  required Student student,
}) async {
  final targetActive = !student.isActive;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _ToggleStudentActiveDialog(
      actor: actor,
      student: student,
      targetActive: targetActive,
    ),
  );

  if (result == true && context.mounted) {
    ref.invalidate(studentsListProvider);
    ref.invalidate(studentsForGroupProvider);
    ref.invalidate(studentHistoryProvider(student.id));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          targetActive
              ? 'تمت إعادة تفعيل الطالب بنجاح.'
              : 'تم تعطيل الطالب بنجاح.',
        ),
      ),
    );
  }
}

class _ToggleStudentActiveDialog extends ConsumerStatefulWidget {
  const _ToggleStudentActiveDialog({
    required this.actor,
    required this.student,
    required this.targetActive,
  });

  final UserProfile actor;
  final Student student;
  final bool targetActive;

  @override
  ConsumerState<_ToggleStudentActiveDialog> createState() =>
      _ToggleStudentActiveDialogState();
}

class _ToggleStudentActiveDialogState
    extends ConsumerState<_ToggleStudentActiveDialog> {
  bool _isSubmitting = false;
  String? _errorMessage;

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(studentsRepositoryProvider).setStudentActive(
            actor: widget.actor,
            studentId: widget.student.id,
            isActive: widget.targetActive,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on OfflineOperationException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on UnauthorizedStudentActionException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = widget.targetActive
              ? 'تعذر إعادة تفعيل الطالب. حاول مرة أخرى.'
              : 'تعذر تعطيل الطالب. حاول مرة أخرى.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.targetActive ? 'إعادة تفعيل الطالب' : 'تعطيل الطالب';
    final message = widget.targetActive
        ? 'هل تريد إعادة تفعيل الطالب «${widget.student.fullName}»؟'
        : 'هل تريد تعطيل الطالب «${widget.student.fullName}»؟ لن يتم حذف سجلاته.';
    final confirmLabel =
        widget.targetActive ? 'تأكيد التفعيل' : 'تأكيد التعطيل';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message),
            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _errorMessage!,
                style: AppTypography.secondary.copyWith(color: AppColors.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed:
                _isSubmitting ? null : () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(confirmLabel),
          ),
        ],
      ),
    );
  }
}

Future<void> _showDeletePermanentlyDialog({
  required BuildContext context,
  required WidgetRef ref,
  required UserProfile actor,
  required Student student,
}) async {
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _DeleteStudentPermanentlyDialog(
      actor: actor,
      student: student,
    ),
  );

  if (deleted == true && context.mounted) {
    ref.invalidate(studentsListProvider);
    ref.invalidate(studentsForGroupProvider);
    ref.invalidate(studentTransfersProvider(student.id));
    ref.invalidate(studentHistoryProvider(student.id));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حذف الطالب نهائياً.')),
    );
    GoRouter.maybeOf(context)?.go(
      '${AppRoutes.homeForRole(actor.role)}/students',
    );
  }
}

class _DeleteStudentPermanentlyDialog extends ConsumerStatefulWidget {
  const _DeleteStudentPermanentlyDialog({
    required this.actor,
    required this.student,
  });

  final UserProfile actor;
  final Student student;

  @override
  ConsumerState<_DeleteStudentPermanentlyDialog> createState() =>
      _DeleteStudentPermanentlyDialogState();
}

class _DeleteStudentPermanentlyDialogState
    extends ConsumerState<_DeleteStudentPermanentlyDialog> {
  bool _isSubmitting = false;
  String? _errorMessage;

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(studentsRepositoryProvider).deleteStudentPermanently(
            actor: widget.actor,
            studentId: widget.student.id,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on OfflineOperationException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on UnauthorizedStudentActionException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'تعذر حذف الطالب نهائياً. حاول مرة أخرى.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('حذف الطالب نهائياً'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'تحذير: حذف الطالب «${widget.student.fullName}» نهائي ولا يمكن التراجع عنه.',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.error),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'سيتم حذف جميع سجلات الطالب المرتبطة أيضاً: الحضور، الحفظ، التقييمات، التحويلات، التاريخ، الملاحظات وحضور النشاطات.',
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'تنبيه: يُعد تعطيل الطالب بديلاً أكثر أماناً إذا كنت تريد الاحتفاظ بالسجلات.',
              style: AppTypography.secondary,
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _errorMessage!,
                style: AppTypography.secondary.copyWith(color: AppColors.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed:
                _isSubmitting ? null : () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('تأكيد الحذف النهائي'),
          ),
        ],
      ),
    );
  }
}
