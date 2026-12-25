import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../data/supabase_groups_repository.dart';
import '../domain/school_group.dart';
import 'groups_providers.dart';

/// شاشة إنشاء وتعديل الفوج وفق إطاري Figma (23:3090 و23:3111).
class GroupFormScreen extends ConsumerStatefulWidget {
  const GroupFormScreen({
    this.groupId,
    super.key,
  });

  final String? groupId;

  bool get isEditMode => groupId != null;

  @override
  ConsumerState<GroupFormScreen> createState() => _GroupFormScreenState();
}

class _GroupFormScreenState extends ConsumerState<GroupFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  GroupGender _gender = GroupGender.male;
  String? _selectedSupervisorId;
  bool _initializedFromGroup = false;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(groupsRepositoryProvider);
      if (widget.isEditMode) {
        await repo.updateGroup(
          groupId: widget.groupId!,
          name: _nameController.text.trim(),
          gender: _gender,
          secondarySupervisorId: _selectedSupervisorId,
        );
      } else {
        await repo.createGroup(
          name: _nameController.text.trim(),
          gender: _gender,
          secondarySupervisorId: _selectedSupervisorId,
        );
      }

      ref.invalidate(groupsListProvider);
      ref.invalidate(assignedGroupsProvider);

      if (!mounted) return;
      context.pop();
    } on OfflineOperationException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } on InvalidGroupDataException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      if (e.code == '23505') {
        setState(() => _errorMessage = 'اسم الفوج مستخدم مسبقاً');
      } else {
        setState(() => _errorMessage = 'تعذر حفظ بيانات الفوج.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'حدث خطأ غير متوقع أثناء حفظ الفوج.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final supervisorsAsync = ref.watch(secondarySupervisorsProvider);
    final groupsAsync =
        widget.isEditMode ? ref.watch(groupsListProvider) : null;

    if (widget.isEditMode && groupsAsync != null && !_initializedFromGroup) {
      groupsAsync.whenData((groups) {
        final match = groups.where((g) => g.id == widget.groupId).toList();
        if (match.isNotEmpty) {
          final existing = match.first;
          _nameController.text = existing.name;
          _gender = existing.gender;
          _selectedSupervisorId = existing.secondarySupervisorId;
          _initializedFromGroup = true;
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditMode ? 'تعديل فوج' : 'إنشاء فوج'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: AppSpacing.md),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.1),
                        borderRadius:
                            BorderRadius.circular(AppSpacing.cardRadius),
                        border: Border.all(color: AppColors.error),
                      ),
                      child: Text(
                        _errorMessage!,
                        style:
                            AppTypography.body.copyWith(color: AppColors.error),
                      ),
                    ),
                  Text('اسم الفوج', style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    controller: _nameController,
                    enabled: !_isSaving,
                    decoration: const InputDecoration(
                        hintText: 'مثال: فوج الإمام نافع'),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'يرجى إدخال اسم الفوج';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('المشرف الثانوي (اختياري)', style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xs),
                  supervisorsAsync.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (_, __) => Text(
                      'تعذر تحميل قائمة المشرفين الثانويين.',
                      style: AppTypography.secondary
                          .copyWith(color: AppColors.error),
                    ),
                    data: (supervisors) {
                      return DropdownButtonFormField<String?>(
                        initialValue: _selectedSupervisorId,
                        decoration: const InputDecoration(),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('دون مشرف ثانوي'),
                          ),
                          ...supervisors.map(
                            (s) => DropdownMenuItem<String?>(
                              value: s.id,
                              child: Text(s.fullName),
                            ),
                          ),
                        ],
                        onChanged: _isSaving
                            ? null
                            : (val) =>
                                setState(() => _selectedSupervisorId = val),
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  ElevatedButton(
                    onPressed: _isSaving ? null : _submit,
                    child: _isSaving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.5, color: Colors.white),
                          )
                        : Text(widget.isEditMode
                            ? 'حفظ التعديلات'
                            : 'إنشاء الفوج'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
