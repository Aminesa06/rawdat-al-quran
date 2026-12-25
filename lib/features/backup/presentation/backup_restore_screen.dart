import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/local_backup_service.dart';
import '../../../core/database/scoped_local_database_provider.dart';

const _fileChannel = MethodChannel('rawdat_al_quran/file_access');

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({super.key});
  @override
  ConsumerState<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  final _service = const LocalBackupService();
  bool _busy = false;
  String? _message;

  Future<void> _save() async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final scope = ref.read(scopedLocalDatabaseProvider);
      final content = await _service.exportJson(scope);
      final saved = await _fileChannel.invokeMethod<bool>('saveBackup', {
        'content': content,
        'suggestedName': 'rawdat_al_quran_backup.json',
      });
      if (mounted) setState(() => _message = saved == true ? 'تم حفظ النسخة الاحتياطية.' : 'تم إلغاء الحفظ.');
    } catch (error) {
      if (mounted) setState(() => _message = 'تعذر إنشاء النسخة: $error');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final content = await _fileChannel.invokeMethod<String>('openBackup');
      if (content == null) { if (mounted) setState(() => _message = 'تم إلغاء اختيار الملف.'); return; }
      final scope = ref.read(scopedLocalDatabaseProvider);
      final preview = _service.inspect(content, ownerUserId: scope.ownerUserId);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الاستعادة'),
        content: Text('الإصدار: ${preview.version}\nعدد الجداول: ${preview.rowCounts.length}\nلن يتم استبدال بيانات موجودة.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('استعادة'))],
      ));
      if (confirmed != true) { setState(() => _message = 'تم إلغاء الاستعادة.'); return; }
      await _service.restore(scope, content);
      if (mounted) setState(() => _message = 'تمت الاستعادة بنجاح.');
    } catch (error) {
      if (mounted) setState(() => _message = 'رُفضت الاستعادة: $error');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('النسخ الاحتياطي والاستعادة')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('تشمل النسخة بيانات التشغيل المحلية الخاصة بالمستخدم الحالي فقط. لا تشمل كلمات المرور أو مفاتيح Supabase أو الملفات الشخصية أو طابور المزامنة.'),
      const SizedBox(height: 20),
      FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_alt), label: const Text('إنشاء نسخة احتياطية')),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: _busy ? null : _restore, icon: const Icon(Icons.restore), label: const Text('استعادة نسخة')),
      if (_busy) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      if (_message != null) Padding(padding: const EdgeInsets.only(top: 20), child: Text(_message!, textAlign: TextAlign.center)),
    ]),
  );
}
