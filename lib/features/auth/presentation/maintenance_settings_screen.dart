import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../../core/services/maintenance_service.dart';
import '../domain/user_profile.dart';
import 'auth_controller.dart';

class MaintenanceSettingsScreen extends ConsumerStatefulWidget {
  const MaintenanceSettingsScreen({super.key});

  @override
  ConsumerState<MaintenanceSettingsScreen> createState() =>
      _MaintenanceSettingsScreenState();
}

class _MaintenanceSettingsScreenState
    extends ConsumerState<MaintenanceSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _messageController = TextEditingController();
  final _reasonController = TextEditingController();
  final _returnController = TextEditingController();
  bool _enabled = false;
  bool _initialized = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _messageController.dispose();
    _reasonController.dispose();
    _returnController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final profile = ref.read(authControllerProvider).profile;
    if (profile?.role != UserRole.admin) {
      setState(() => _error = 'إعدادات الصيانة متاحة للأدمن فقط.');
      return;
    }
    final client = ref.read(supabaseClientProvider);
    if (client == null) {
      setState(() => _error = 'يتطلب حفظ إعدادات الصيانة اتصالاً بالخادم.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      ref.read(directWriteGuardProvider).validateCurrentUserRemote(
        operation: DirectWriteOperation.account,
        allowedRoles: const {UserRole.admin},
      );
      final config = MaintenanceConfig(
        enabled: _enabled,
        message: _messageController.text.trim(),
        reason: _reasonController.text.trim(),
        expectedReturn: _returnController.text.trim().isEmpty
            ? null
            : _returnController.text.trim(),
      );
      final updated = await client.from('app_settings').update({
        'value': config.toJson(),
        'updated_by': profile!.id,
      }).eq('key', 'maintenance_mode').select();
      if (updated.isEmpty) {
        if (mounted) {
          setState(() => _error = 'لم يتم حفظ إعدادات الصيانة على الخادم.');
        }
        return;
      }
      ref.read(maintenanceConfigProvider.notifier).state = config;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ إعدادات الصيانة.')),
        );
      }
    } on DirectWriteGuardException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() => _error = 'تعذر حفظ إعدادات الصيانة (${error.code}).');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    if (profile?.role != UserRole.admin) {
      return Scaffold(
        appBar: AppBar(title: Text('إعدادات الصيانة')),
        body: Center(child: Text('إعدادات الصيانة متاحة للأدمن فقط.')),
      );
    }

    final config = ref.watch(maintenanceConfigProvider);
    if (!_initialized) {
      _initialized = true;
      _enabled = config.enabled;
      _messageController.text = config.message;
      _reasonController.text = config.reason;
      _returnController.text = config.expectedReturn ?? '';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات الصيانة')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('وضع الصيانة مفعّل'),
              value: _enabled,
              onChanged:
                  _saving ? null : (value) => setState(() => _enabled = value),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _reasonController,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'سبب الصيانة'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _messageController,
              enabled: !_saving,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'رسالة المستخدمين'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _returnController,
              enabled: !_saving,
              decoration:
                  const InputDecoration(labelText: 'موعد العودة المتوقع'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              child: const Text('حفظ إعدادات الصيانة'),
            ),
          ),
        ),
      ),
    );
  }
}