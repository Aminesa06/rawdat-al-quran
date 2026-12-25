import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../../groups/presentation/groups_providers.dart';
import '../data/supabase_students_repository.dart';
import 'students_providers.dart';

/// شاشة إنشاء وتعديل ملف الطالب وفق إطاري Figma (23:2622 و23:2643).
class StudentFormScreen extends ConsumerStatefulWidget {
  const StudentFormScreen({
    this.studentId,
    this.initialGroupId,
    super.key,
  });

  final String? studentId;
  final String? initialGroupId;

  bool get isEditMode => studentId != null;

  @override
  ConsumerState<StudentFormScreen> createState() => _StudentFormScreenState();
}

class _StudentFormScreenState extends ConsumerState<StudentFormScreen> {
  static final RegExp _algerianPhoneRegex = RegExp(r'^0[567][0-9]{8}$');

  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _guardianNameController = TextEditingController();
  final _guardianPhoneController = TextEditingController();

  DateTime? _birthDate;
  String? _selectedGroupId;
  bool _initializedFromStudent = false;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _selectedGroupId = widget.initialGroupId;
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _guardianNameController.dispose();
    _guardianPhoneController.dispose();
    super.dispose();
  }

  int _computeAge(DateTime birthDate) {
    final now = DateTime.now();
    var age = now.year - birthDate.year;
    if (now.month < birthDate.month ||
        (now.month == birthDate.month && now.day < birthDate.day)) {
      age--;
    }
    return age < 0 ? 0 : age;
  }

  String _formatBirthDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year.toString().padLeft(4, '0')}';
  }

  bool get _formReady {
    final phone = _guardianPhoneController.text.trim();
    final groupReady = widget.isEditMode ||
        (_selectedGroupId != null && _selectedGroupId!.isNotEmpty);
    return _firstNameController.text.trim().isNotEmpty &&
        _lastNameController.text.trim().isNotEmpty &&
        _guardianNameController.text.trim().isNotEmpty &&
        (phone.isEmpty || _algerianPhoneRegex.hasMatch(phone)) &&
        _birthDate != null &&
        groupReady;
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 10, 1, 1),
      firstDate: DateTime(1950),
      lastDate: now,
    );
    if (picked != null && mounted) {
      setState(() => _birthDate = picked);
    }
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_birthDate == null) {
      setState(() => _errorMessage = 'يرجى تحديد تاريخ الميلاد.');
      return;
    }
    if (!widget.isEditMode &&
        (_selectedGroupId == null || _selectedGroupId!.isEmpty)) {
      setState(() => _errorMessage = 'يرجى اختيار الفوج.');
      return;
    }

    final actor = ref.read(authControllerProvider).profile;
    if (actor == null) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(studentsRepositoryProvider);
      if (widget.isEditMode) {
        await repo.updateStudent(
          actor: actor,
          studentId: widget.studentId!,
          firstName: _firstNameController.text.trim(),
          lastName: _lastNameController.text.trim(),
          birthDate: _birthDate!,
          guardianName: _guardianNameController.text.trim(),
          guardianPhone: _guardianPhoneController.text.trim(),
        );
      } else {
        await repo.createStudent(
          actor: actor,
          firstName: _firstNameController.text.trim(),
          lastName: _lastNameController.text.trim(),
          birthDate: _birthDate!,
          guardianName: _guardianNameController.text.trim(),
          guardianPhone: _guardianPhoneController.text.trim(),
          groupId: _selectedGroupId!,
        );
      }

      ref.invalidate(studentsListProvider);
      ref.invalidate(studentsForGroupProvider);
      if (!mounted) return;
      context.pop();
    } on OfflineOperationException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } on InvalidStudentDataException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } on UnauthorizedStudentActionException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'تعذر حفظ بيانات الطالب.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    if (profile == null || profile.role == UserRole.instructor) {
      return Scaffold(
        appBar: AppBar(title: const Text('بيانات الطالب')),
        body: const Center(child: Text('لا تملك صلاحية إدارة الطلبة.')),
      );
    }

    final groupsAsync = ref.watch(groupsListProvider);
    final studentsAsync =
        widget.isEditMode ? ref.watch(studentsListProvider) : null;

    if (widget.isEditMode &&
        studentsAsync != null &&
        !_initializedFromStudent) {
      studentsAsync.whenData((students) {
        final match = students.where((s) => s.id == widget.studentId).toList();
        if (match.isNotEmpty) {
          final existing = match.first;
          _firstNameController.text = existing.firstName;
          _lastNameController.text = existing.lastName;
          _guardianNameController.text = existing.guardianName;
          _guardianPhoneController.text = existing.guardianPhone ?? '';
          _birthDate = existing.birthDate;
          _selectedGroupId = existing.groupId;
          _initializedFromStudent = true;
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditMode ? 'تعديل بيانات الطالب' : 'إضافة طالب'),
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
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _firstNameController,
                          enabled: !_isSaving,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'الاسم'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'يرجى إدخال الاسم'
                              : null,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: TextFormField(
                          controller: _lastNameController,
                          enabled: !_isSaving,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'اللقب'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'يرجى إدخال اللقب'
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isSaving ? null : _pickBirthDate,
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(
                            _birthDate == null
                                ? 'تاريخ الميلاد'
                                : _formatBirthDate(_birthDate!),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'العمر'),
                          child: Text(
                            _birthDate == null
                                ? '—'
                                : '${_computeAge(_birthDate!)} سنة',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('اسم ولي الأمر', style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    controller: _guardianNameController,
                    enabled: !_isSaving,
                    onChanged: (_) => setState(() {}),
                    decoration:
                        const InputDecoration(hintText: 'أدخل اسم ولي الأمر'),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'يرجى إدخال اسم ولي الأمر'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('هاتف ولي الأمر', style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    controller: _guardianPhoneController,
                    enabled: !_isSaving,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(hintText: '05XXXXXXXX'),
                    validator: (v) {
                      final trimmed = v?.trim() ?? '';
                      if (trimmed.isEmpty) return null;
                      if (!_algerianPhoneRegex.hasMatch(trimmed)) {
                        return 'رقم الهاتف يجب أن يتكون من 10 أرقام ويبدأ بـ 05 أو 06 أو 07';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('الفوج', style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xs),
                  groupsAsync.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (_, __) => Text(
                      'تعذر تحميل الأفواج.',
                      style: AppTypography.secondary
                          .copyWith(color: AppColors.error),
                    ),
                    data: (groups) {
                      if (widget.isEditMode) {
                        final currentGroup = groups
                            .where((g) => g.id == _selectedGroupId)
                            .map((g) => g.name)
                            .firstOrNull;
                        return InputDecorator(
                          decoration: const InputDecoration(enabled: false),
                          child: Text(currentGroup ?? 'الفوج الحالي',
                              style: AppTypography.body),
                        );
                      }
                      return DropdownButtonFormField<String>(
                        initialValue: _selectedGroupId,
                        decoration:
                            const InputDecoration(hintText: 'اختر الفوج'),
                        items: groups
                            .map(
                              (g) => DropdownMenuItem<String>(
                                value: g.id,
                                child: Text(g.name),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: _isSaving
                            ? null
                            : (val) => setState(() => _selectedGroupId = val),
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'يرجى اختيار الفوج'
                            : null,
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  ElevatedButton(
                    onPressed: _isSaving || !_formReady ? null : _submit,
                    child: _isSaving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.5, color: Colors.white),
                          )
                        : Text(widget.isEditMode
                            ? 'حفظ التعديلات'
                            : 'إضافة الطالب'),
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
