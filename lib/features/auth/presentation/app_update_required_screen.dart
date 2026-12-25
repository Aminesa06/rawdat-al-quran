import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/app_update_service.dart';

class AppUpdateRequiredScreen extends ConsumerWidget {
  const AppUpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(appUpdateProvider);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.system_update_outlined, size: 56),
              const SizedBox(height: 16),
              const Text('يرجى تحديث التطبيق', style: TextStyle(fontSize: 22)),
              if (info.latestVersionName.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('النسخة المطلوبة: ${info.latestVersionName}'),
              ],
              const SizedBox(height: 20),
              if (info.hasUsableUpdateUrl)
                FilledButton(
                  onPressed: () => launchUrl(
                    Uri.parse(info.updateUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('تحديث التطبيق'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
