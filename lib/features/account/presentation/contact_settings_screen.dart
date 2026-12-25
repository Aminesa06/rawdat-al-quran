import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../../core/services/contact_links_service.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';

class ContactSettingsScreen extends ConsumerStatefulWidget {
  const ContactSettingsScreen({super.key});

  @override
  ConsumerState<ContactSettingsScreen> createState() =>
      _ContactSettingsScreenState();
}

class _ContactSettingsScreenState extends ConsumerState<ContactSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mosqueFacebook = TextEditingController();
  final _schoolFacebook = TextEditingController();
  final _devFacebook = TextEditingController();
  final _devTelegram = TextEditingController();
  final _devWhatsapp = TextEditingController();
  final _devEmail = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  // لا نسمح بالحفظ إلا إذا حُمّلت القيم من الخادم، حتى لا نمسحها بقيم فارغة.
  bool _loadedFromServer = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _mosqueFacebook,
      _schoolFacebook,
      _devFacebook,
      _devTelegram,
      _devWhatsapp,
      _devEmail,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await ref.read(contactLinksServiceProvider).fetchContactLinks();
      if (!mounted) return;
      _mosqueFacebook.text = data.mosquePageUrl;
      _schoolFacebook.text = data.schoolFacebookUrl;
      _devFacebook.text = data.developerFacebookUrl;
      _devTelegram.text = data.developerTelegramUrl;
      _devWhatsapp.text = data.developerWhatsapp;
      _devEmail.text = data.developerEmail;
      setState(() {
        _loading = false;
        _loadedFromServer = !data.hasError && !data.isFromCache;
        if (!_loadedFromServer) {
          _error = 'تعذر تحميل المعلومات من الخادم، لذلك الحفظ معطّل.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'تعذر تحميل معلومات التواصل.';
        });
      }
    }
  }

  String? _optionalPhone(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty || RegExp(r'^0[567][0-9]{8}$').hasMatch(text)) return null;
    return 'أدخل رقمًا جزائريًا صحيحًا أو اترك الحقل فارغًا.';
  }

  String? _optionalUrl(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      return 'أدخل رابطًا صحيحًا يبدأ بـ http أو https.';
    }
    return null;
  }

  String? _optionalEmail(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)) {
      return null;
    }
    return 'أدخل بريدًا إلكترونيًا صحيحًا.';
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final profile = ref.read(authControllerProvider).profile;
    if (profile?.role != UserRole.admin) {
      setState(() => _error = 'إدارة معلومات التواصل متاحة للأدمن فقط.');
      return;
    }
    final client = ref.read(supabaseClientProvider);
    if (client == null) {
      setState(() => _error = 'يتطلب الحفظ اتصالاً بالخادم.');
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
      final current =
          await ref.read(contactLinksServiceProvider).fetchContactLinks();
      if (current.hasError || current.isFromCache) {
        if (mounted) {
          setState(() => _error = 'تعذر الاتصال بالخادم، لم يتم الحفظ.');
        }
        return;
      }
      final value = current.toJson()
        ..addAll({
          'mosque_page_url': _mosqueFacebook.text.trim(),
          'school_facebook_url': _schoolFacebook.text.trim(),
          'developer_facebook_url': _devFacebook.text.trim(),
          'developer_telegram_url': _devTelegram.text.trim(),
          'developer_whatsapp': _devWhatsapp.text.trim(),
          'developer_email': _devEmail.text.trim(),
        });
      final response = await client.from('app_settings').update({
        'value': value,
        'updated_by': profile!.id,
      }).eq('key', 'contact_links').select('key');
      if (response.isEmpty) {
        throw const PostgrestException(
            message: 'No row updated', code: 'PGRST116');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ معلومات التواصل.')),
      );
    } on DirectWriteGuardException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() => _error = 'تعذر حفظ معلومات التواصل (${error.code}).');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    TextInputType type,
    String? Function(String?) validator,
  ) {
    return TextFormField(
      controller: controller,
      keyboardType: type,
      decoration: InputDecoration(labelText: label),
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin =
        ref.watch(authControllerProvider).profile?.role == UserRole.admin;
    if (!isAdmin) {
      return const Scaffold(
          body: Center(child: Text('إدارة معلومات التواصل متاحة للأدمن فقط.')));
    }
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة معلومات التواصل')),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              const Text('المسجد والمدرسة'),
              _field(_mosqueFacebook, 'رابط فيسبوك المسجد', TextInputType.url,
                  _optionalUrl),
              _field(_schoolFacebook, 'رابط فيسبوك المدرسة', TextInputType.url,
                  _optionalUrl),
              const SizedBox(height: AppSpacing.md),
              const Text('مطوّر التطبيق'),
              _field(_devFacebook, 'رابط فيسبوك المطوّر', TextInputType.url,
                  _optionalUrl),
              _field(_devTelegram, 'رابط تيليغرام (https://t.me/...)',
                  TextInputType.url, _optionalUrl),
              _field(_devWhatsapp, 'رقم واتساب (0XXXXXXXXX)',
                  TextInputType.phone, _optionalPhone),
              _field(_devEmail, 'البريد الإلكتروني للمطوّر',
                  TextInputType.emailAddress, _optionalEmail),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: ElevatedButton(
            onPressed: _saving || !_loadedFromServer ? null : _save,
            child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ معلومات التواصل'),
          ),
        ),
      ),
    );
  }
}