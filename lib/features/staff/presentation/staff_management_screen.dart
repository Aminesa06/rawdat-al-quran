import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_staff_repository.dart';
import '../domain/staff_member.dart';
import '../domain/staff_management_policy.dart';
import 'staff_providers.dart';

class StaffManagementScreen extends ConsumerStatefulWidget {
  const StaffManagementScreen({this.embedded = false, super.key});

  final bool embedded;

  @override
  ConsumerState<StaffManagementScreen> createState() =>
      _StaffManagementScreenState();
}

class _StaffManagementScreenState extends ConsumerState<StaffManagementScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _roleFilter;

  Future<void> _resetPassword(StaffMember member) async {
    final actorRole = ref.read(authControllerProvider).profile?.role;
    if (actorRole == null ||
        !StaffManagementPolicy.canResetPassword(
          actorRole: actorRole,
          targetRole: member.role,
        )) {
      return;
    }
    final result = await showDialog<_PasswordResetResult>(
      context: context,
      builder: (_) => const _PasswordResetDialog(),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(staffRepositoryProvider).resetPassword(
            member: member,
            newPassword: result.password,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تمت إعادة تعيين كلمة المرور.')),
      );
      ref.invalidate(staffListProvider(_query));
    } on StaffOfflineException catch (error) {
      _showError(error.message);
    } on StaffAuthorizationException catch (error) {
      _showError(error.message);
    } on StaffValidationException catch (error) {
      _showError(error.message);
    } on StaffRemoteException catch (error) {
      _showError(error.message);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _edit(StaffMember member) async {
    final role = ref.read(authControllerProvider).profile?.role;
    if (role == null) return;
    context.go('${AppRoutes.homeForRole(role)}/staff/${member.id}');
  }

  Future<void> _create() async {
    final role = ref.read(authControllerProvider).profile?.role;
    if (role == null) return;
    context.go('${AppRoutes.homeForRole(role)}/staff/create');
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    if (profile == null ||
        !StaffManagementPolicy.canManageDirectory(profile.role)) {
      return const Scaffold(
        body: Center(child: Text('لا تملك صلاحية إدارة الحسابات.')),
      );
    }

    final staffAsync = ref.watch(staffListProvider(_query));
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              labelText: 'بحث بالاسم أو اسم المستخدم',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.screenMargin,
            0,
            AppSpacing.screenMargin,
            AppSpacing.sm,
          ),
          child: DropdownButtonFormField<String?>(
            value: _roleFilter,
            decoration: const InputDecoration(labelText: 'تصفية حسب الدور'),
            items: const [
              DropdownMenuItem<String?>(value: null, child: Text('كل الأدوار')),
              DropdownMenuItem<String?>(
                  value: 'instructor', child: Text('مؤطر')),
              DropdownMenuItem<String?>(
                value: 'secondary_supervisor',
                child: Text('مشرف ثانوي'),
              ),
              DropdownMenuItem<String?>(
                value: 'main_supervisor',
                child: Text('مشرف رئيسي'),
              ),
            ],
            onChanged: (value) => setState(() => _roleFilter = value),
          ),
        ),
        Expanded(
          child: staffAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Text(_loadErrorMessage(error)),
            ),
            data: (members) {
              final visibleMembers = _roleFilter == null
                  ? members
                  : members
                      .where((member) => member.role.dbValue == _roleFilter)
                      .toList(growable: false);
              if (visibleMembers.isEmpty) {
                return const Center(child: Text('لا توجد حسابات مطابقة.'));
              }
              return RefreshIndicator(
                onRefresh: () async =>
                    ref.invalidate(staffListProvider(_query)),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.screenMargin,
                    vertical: AppSpacing.xs,
                  ),
                  children: [
                    Card(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.screenMargin),
                        itemCount: visibleMembers.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final member = visibleMembers[index];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: AppColors.secondaryLight,
                              child: Icon(
                                member.role == UserRole.instructor
                                    ? Icons.school_outlined
                                    : Icons.supervisor_account_outlined,
                                color: AppColors.primary,
                              ),
                            ),
                            title: Text(member.fullName,
                                style: AppTypography.bodyMedium),
                            subtitle: Text(
                              '${member.username} · ${_roleLabel(member.role)}',
                              style: AppTypography.secondary,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(member.isActive ? 'نشط' : 'غير نشط'),
                                if (member.role != UserRole.mainSupervisor)
                                  IconButton(
                                    tooltip: 'تعديل',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _edit(member),
                                  ),
                                if (StaffManagementPolicy.canResetPassword(
                                  actorRole: profile.role,
                                  targetRole: member.role,
                                ))
                                  IconButton(
                                    tooltip: 'إعادة تعيين كلمة المرور',
                                    icon: const Icon(Icons.lock_reset_outlined),
                                    onPressed: () => _resetPassword(member),
                                  ),
                              ],
                            ),
                          );
                        },
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.screenMargin),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('إنشاء حساب'),
              ),
            ),
          ),
        ),
      ],
    );

    if (widget.embedded) return content;

    return Scaffold(
      appBar: AppBar(
        title: const Text('المؤطرون و المشرفون'),
        actions: [
          IconButton(
            tooltip: 'إنشاء حساب',
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: _create,
          ),
        ],
      ),
      body: content,
    );
  }

  String _roleLabel(UserRole role) {
    switch (role) {
      case UserRole.instructor:
        return 'مؤطر';
      case UserRole.secondarySupervisor:
        return 'مشرف ثانوي';
      case UserRole.admin:
        return 'أدمن';
      case UserRole.mainSupervisor:
        return 'مشرف رئيسي';
    }
  }

  String _loadErrorMessage(Object error) {
    if (error is StaffOfflineException) return error.message;
    if (error is StaffAuthorizationException) return error.message;
    if (error is StaffValidationException) return error.message;
    if (error is StaffRemoteException) return error.message;
    return 'تعذر تحميل الحسابات. حاول مرة أخرى.';
  }
}

class _PasswordResetResult {
  const _PasswordResetResult(this.password);

  final String password;
}

class _PasswordResetDialog extends StatefulWidget {
  const _PasswordResetDialog();

  @override
  State<_PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<_PasswordResetDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إعادة تعيين كلمة المرور'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _passwordController,
              obscureText: true,
              autofocus: true,
              decoration:
                  const InputDecoration(labelText: 'كلمة المرور الجديدة'),
              validator: (value) => value == null || value.length < 8
                  ? 'كلمة المرور يجب أن تتكون من 8 أحرف على الأقل'
                  : null,
            ),
            TextFormField(
              controller: _confirmationController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور'),
              validator: (value) => value != _passwordController.text
                  ? 'تأكيد كلمة المرور غير مطابق'
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(
              _PasswordResetResult(_passwordController.text),
            );
          },
          child: const Text('إعادة التعيين'),
        ),
      ],
    );
  }
}

class _StaffEditResult {
  const _StaffEditResult({
    required this.fullName,
    required this.isActive,
    required this.role,
  });

  final String fullName;
  final bool isActive;
  final String role;
}

class _StaffCreateResult {
  const _StaffCreateResult({
    required this.username,
    required this.fullName,
    required this.password,
    required this.role,
  });

  final String username;
  final String fullName;
  final String password;
  final String role;
}

class _StaffCreateDialog extends StatefulWidget {
  const _StaffCreateDialog({required this.actorRole});

  final UserRole actorRole;

  @override
  State<_StaffCreateDialog> createState() => _StaffCreateDialogState();
}

class _StaffCreateDialogState extends State<_StaffCreateDialog> {
  final _usernameController = TextEditingController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  late String _role;

  List<String> get _allowedRoles => widget.actorRole == UserRole.admin
      ? const ['instructor', 'secondary_supervisor', 'main_supervisor']
      : const ['instructor', 'secondary_supervisor'];

  @override
  void initState() {
    super.initState();
    _role = _allowedRoles.first;
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إنشاء حساب'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _usernameController,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'اسم المستخدم'),
            ),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'الاسم الكامل'),
            ),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration:
                  const InputDecoration(labelText: 'كلمة المرور الأولية'),
            ),
            DropdownButtonFormField<String>(
              value: _role,
              decoration: const InputDecoration(labelText: 'الدور'),
              items: [
                if (_allowedRoles.contains('instructor'))
                  const DropdownMenuItem(
                      value: 'instructor', child: Text('مؤطر')),
                if (_allowedRoles.contains('secondary_supervisor'))
                  const DropdownMenuItem(
                    value: 'secondary_supervisor',
                    child: Text('مشرف ثانوي'),
                  ),
                if (_allowedRoles.contains('main_supervisor'))
                  const DropdownMenuItem(
                    value: 'main_supervisor',
                    child: Text('مشرف رئيسي'),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _role = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(
            _StaffCreateResult(
              username: _usernameController.text,
              fullName: _nameController.text,
              password: _passwordController.text,
              role: _role,
            ),
          ),
          child: const Text('إنشاء'),
        ),
      ],
    );
  }
}

class _StaffEditDialog extends StatefulWidget {
  const _StaffEditDialog({required this.member});
  final StaffMember member;

  @override
  State<_StaffEditDialog> createState() => _StaffEditDialogState();
}

class _StaffEditDialogState extends State<_StaffEditDialog> {
  late final TextEditingController _nameController;
  late bool _isActive;
  late String _role;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.member.fullName);
    _isActive = widget.member.isActive;
    _role = widget.member.role.dbValue;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تعديل الحساب'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'الاسم الكامل'),
          ),
          DropdownButtonFormField<String>(
            value: _role,
            decoration: const InputDecoration(labelText: 'الدور'),
            items: const [
              DropdownMenuItem(value: 'instructor', child: Text('مؤطر')),
              DropdownMenuItem(
                value: 'secondary_supervisor',
                child: Text('مشرف ثانوي'),
              ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _role = value);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('الحساب نشط'),
            value: _isActive,
            onChanged: (value) => setState(() => _isActive = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(
            _StaffEditResult(
              fullName: _nameController.text,
              isActive: _isActive,
              role: _role,
            ),
          ),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
