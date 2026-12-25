import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/services/contact_links_service.dart';

/// شاشة «تواصلوا معنا» وفق تصميم Figma (54:604, 75:2738, 75:2762).
class ContactUsScreen extends ConsumerStatefulWidget {
  const ContactUsScreen({this.onOpenUrl, super.key});

  final Future<void> Function(String url)? onOpenUrl;

  @override
  ConsumerState<ContactUsScreen> createState() => _ContactUsScreenState();
}

class _ContactUsScreenState extends ConsumerState<ContactUsScreen> {
  ContactLinksData? _data;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final result = await ref.read(contactLinksServiceProvider).fetchContactLinks();
    if (!mounted) return;
    setState(() {
      _data = result;
      _isLoading = false;
    });
  }

  Future<void> _handleOpenUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    final isWeb = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    final isMail =
        uri != null && uri.scheme == 'mailto' && uri.path.contains('@');
    if (uri == null || (!isWeb && !isMail)) {
      _showOpenError(url, 'الرابط غير صالح.');
      return;
    }

    try {
      final customHandler = widget.onOpenUrl;
      if (customHandler != null) {
        await customHandler(url);
        return;
      }

      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        _showOpenError(url, 'تعذر فتح الرابط.');
      }
    } catch (_) {
      _showOpenError(url, 'تعذر فتح الرابط.');
    }
  }

  void _showOpenError(String url, String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'نسخ الرابط',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
          },
        ),
      ),
    );
  }

  /// يحوّل الرقم المحلي 0XXXXXXXXX إلى رابط واتساب دولي.
  String _whatsappUrl(String number) {
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    final international =
        digits.startsWith('0') ? '213${digits.substring(1)}' : digits;
    return 'https://wa.me/$international';
  }

  Widget _tile(IconData icon, String title, String value, String url) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(title, style: AppTypography.bodyMedium),
      subtitle: Text(value, style: AppTypography.secondary),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => _handleOpenUrl(url),
    );
  }

  Widget _section(String title, List<Widget> tiles) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppTypography.sectionTitle),
        const SizedBox(height: AppSpacing.sm),
        Card(
          child: tiles.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text('لا توجد روابط مضافة حالياً.',
                      style: AppTypography.secondary),
                )
              : Column(children: tiles),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تواصلوا معنا')),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final data = _data;
    if (data == null || data.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: AppSpacing.sm),
              Text('تعذر تحميل روابط التواصل.', style: AppTypography.body),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                onPressed: _load,
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screenMargin),
      children: [
        if (data.isFromCache)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
              border: Border.all(color: AppColors.warning),
            ),
            child: Text(
              'يتم عرض نسخة محفوظة محلياً لعدم توفر اتصال بالخادم.',
              style: AppTypography.secondary.copyWith(color: AppColors.warning),
            ),
          ),
        _section('المسجد والمدرسة', [
          if (data.mosquePageUrl.isNotEmpty)
            _tile(Icons.mosque_outlined, 'فيسبوك المسجد', data.mosquePageUrl,
                data.mosquePageUrl),
          if (data.schoolFacebookUrl.isNotEmpty)
            _tile(Icons.school_outlined, 'فيسبوك المدرسة',
                data.schoolFacebookUrl, data.schoolFacebookUrl),
        ]),
        _section('مطوّر التطبيق', [
          if (data.developerFacebookUrl.isNotEmpty)
            _tile(Icons.facebook, 'فيسبوك', data.developerFacebookUrl,
                data.developerFacebookUrl),
          if (data.developerTelegramUrl.isNotEmpty)
            _tile(Icons.send_outlined, 'تيليغرام', data.developerTelegramUrl,
                data.developerTelegramUrl),
          if (data.developerWhatsapp.isNotEmpty)
            _tile(Icons.chat_outlined, 'واتساب', data.developerWhatsapp,
                _whatsappUrl(data.developerWhatsapp)),
          if (data.developerEmail.isNotEmpty)
            _tile(Icons.email_outlined, 'البريد الإلكتروني',
                data.developerEmail, 'mailto:${data.developerEmail}'),
          for (final link in data.developerLinks)
            _tile(Icons.link, link.label, link.url, link.url),
        ]),
      ],
    );
  }
}