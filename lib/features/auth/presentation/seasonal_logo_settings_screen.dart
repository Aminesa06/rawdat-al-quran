import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_provider.dart';
import '../../../core/services/seasonal_logo_service.dart';
import '../domain/user_profile.dart';
import 'auth_controller.dart';

class SeasonalLogoSettingsScreen extends ConsumerStatefulWidget {
  const SeasonalLogoSettingsScreen({super.key});

  @override
  ConsumerState<SeasonalLogoSettingsScreen> createState() =>
      _SeasonalLogoSettingsScreenState();
}

class _SeasonalLogoSettingsScreenState
    extends ConsumerState<SeasonalLogoSettingsScreen> {
  bool _saving = false;
  String? _error;

  Future<void> _save(SeasonalLogo logo) async {
    final profile = ref.read(authControllerProvider).profile;
    final client = ref.read(supabaseClientProvider);
    if (profile?.role != UserRole.admin) {
      setState(() => _error = 'إدارة الشعار متاحة للأدمن فقط.');
      return;
    }
    if (client == null) {
      setState(() => _error = 'يتطلب تغيير الشعار اتصالاً بالخادم.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      final response = await client.from('app_settings').update({
        'value': logo.name,
        'updated_by': profile!.id,
      }).eq('key', 'seasonal_logo').select('key');
      if (response.length != 1) {
        throw const PostgrestException(message: 'No setting row updated', code: 'PGRST116');
      }
      await ref.read(seasonalLogoServiceProvider).refreshFromRemote();
      ref.read(seasonalLogoProvider.notifier).setLogo(logo);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الشعار الموسمي.')),
      );
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _error = 'تعذر حفظ الشعار (${error.code}).');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(authControllerProvider).profile?.role == UserRole.admin;
    final selected = ref.watch(seasonalLogoProvider);
    if (!isAdmin) return const Scaffold(body: Center(child: Text('إدارة الشعار متاحة للأدمن فقط.')));
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الشعار الموسمي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          for (final logo in SeasonalLogo.values)
            RadioListTile<SeasonalLogo>(
              value: logo,
              groupValue: selected,
              title: Text(switch (logo) { SeasonalLogo.normal => 'العادي', SeasonalLogo.ramadan => 'رمضان', SeasonalLogo.eid => 'العيد' }),
              onChanged: _saving ? null : (value) { if (value != null) _save(value); },
            ),
        ],
      ),
    );
  }
}
