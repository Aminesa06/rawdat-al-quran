import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_staff_repository.dart';
import '../domain/staff_management_policy.dart';
import '../domain/staff_member.dart';
import 'staff_providers.dart';

class StaffFormScreen extends ConsumerStatefulWidget {
  const StaffFormScreen({this.staffId, super.key});

  final String? staffId;

  bool get isEditMode => staffId != null;

  @override
  ConsumerState<StaffFormScreen> createState() => _StaffFormScreenState();
}

class _StaffFormScreenState extends ConsumerState<StaffFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  String? _role;
  bool _isActive = true;
  bool _isSaving = false;
  bool _initialized = false;
  String? _errorMessage;

  @override
  void dispose() {
    _usernameController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  List<String> _allowedRoles(UserRole actorRole, {String? currentRole}) {
    final roles = actorRole == UserRole.admin
        ? <String>['instructor', 'secondary_supervisor', 'main_supervisor']
        : <String>['instructor', 'secondary_supervisor'];
    if (currentRole != null && !roles.contains(currentRole)) {
      roles.add(currentRole);
    }
    return roles;
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'instructor':
        return 'مؤطر';
      case 'secondary_supervisor':
        return 'مشرف ثانوي';
      case 'main_supervisor':
        return 'مشرف رئيسي';
      default:
        return role;
    }
  }

  String _newIdempotencyKey() {
    final random = Random.secure();
    return List<int>.generate(24, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  String _errorText(Object error) {
    if (error is StaffOfflineException) return error.message;
    if (error is StaffAuthorizationException) return error.message;
    if (error is StaffValidationException) return error.message;
    if (error is StaffRemoteException) return error.message;
    return 'تعذر حفظ بيانات الحساب.';
  }

  Future<void> _submit(UserProfile actor, StaffMember? member) async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) return;
    final role = _role;
    if (role == null) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final repository = ref.read(staffRepositoryProvider);
      if (member == null) {
        await repository.createStaff(
          username: _usernameController.text.trim(),
          fullName: _nameController.text.trim(),
          password: _passwordController.text,
          role: role,
          idempotencyKey: _newIdempotencyKey(),
        );
      } else {
        await repository.updateStaff(
          member: member,
          fullName: _nameController.text.trim(),
          isActive: _isActive,
          role: role,
        );
      }
      ref.invalidate(staffListProvider(''));
      if (mounted) context.pop();
    } catch (error) {
      if (mounted) setState(() => _errorMessage = _errorText(error));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(authControllerProvider).profile;
    if (actor == null ||
        !StaffManagementPolicy.canManageDirectory(actor.role)) {
      return const Scaffold(
        body: Center(child: Text('لا تملك صلاحية إدارة الحسابات.')),
      );
    }

    final memberAsync = widget.isEditMode
        ? ref.watch(staffListProvider(''))
        : const AsyncValue.data(<StaffMember>[]);

    return memberAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text('الحساب')),
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('الحساب')),
        body: Center(child: Text(_errorText(error))),
      ),
      data: (members) {
        final member = widget.staffId == null
            ? null
            : members.where((item) => item.id == widget.staffId).firstOrNull;
        if (widget.isEditMode && member == null) {
          return Scaffold(
            appBar: AppBar(title: Text('الحساب')),
            body: Center(child: Text('الحساب غير موجود.')),
          );
        }

        if (!_initialized) {
          _initialized = true;
          _usernameController.text = member?.username ?? '';
          _nameController.text = member?.fullName ?? '';
          _role = member?.role.dbValue ?? _allowedRoles(actor.role).first;
          _isActive = member?.isActive ?? true;
        }

        final roles =
            _allowedRoles(actor.role, currentRole: member?.role.dbValue);
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.isEditMode ? 'ملف الحساب' : 'إنشاء حساب'),
          ),
          body: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.screenMargin),
              children: [
                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Text(
                      _errorMessage!,
                      style: AppTypography.body.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                TextFormField(
                  controller: _usernameController,
                  enabled: !widget.isEditMode && !_isSaving,
                  decoration: const InputDecoration(labelText: 'اسم المستخدم'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'يرجى إدخال اسم المستخدم'
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _nameController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'يرجى إدخال الاسم الكامل'
                      : null,
                ),
                if (!widget.isEditMode) ...[
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _passwordController,
                    enabled: !_isSaving,
                    obscureText: true,
                    decoration:
                        const InputDecoration(labelText: 'كلمة المرور الأولية'),
                    validator: (value) => value == null || value.length < 8
                        ? 'كلمة المرور يجب أن تتكون من 8 أحرف على الأقل'
                        : null,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  value: _role,
                  decoration: const InputDecoration(labelText: 'الدور'),
                  items: roles
                      .map((role) => DropdownMenuItem<String>(
                            value: role,
                            child: Text(_roleLabel(role)),
                          ))
                      .toList(growable: false),
                  onChanged: _isSaving
                      ? null
                      : (value) => setState(() => _role = value),
                ),
                if (widget.isEditMode) ...[
                  const SizedBox(height: AppSpacing.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('الحساب نشط'),
                    value: _isActive,
                    onChanged: _isSaving
                        ? null
                        : (value) => setState(() => _isActive = value),
                  ),
                ],
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenMargin),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : () => _submit(actor, member),
                  child: Text(
                      widget.isEditMode ? 'حفظ التعديلات' : 'إنشاء الحساب'),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
