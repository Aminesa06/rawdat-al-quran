import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/student_csv_transfer_service.dart';
import '../data/supabase_students_repository.dart';
import 'students_providers.dart';

const _csvChannel = MethodChannel('rawdat_al_quran/file_access');

class StudentCsvScreen extends ConsumerStatefulWidget {
  const StudentCsvScreen({super.key});
  @override ConsumerState<StudentCsvScreen> createState() => _StudentCsvScreenState();
}

class _StudentCsvScreenState extends ConsumerState<StudentCsvScreen> {
  final service = StudentCsvTransferService();
  String? message;
  bool busy = false;

  Future<void> _export() async {
    final user = ref.read(authControllerProvider).profile;
    if (user == null) return;
    setState(() => busy = true);
    try {
      final students = await ref.read(studentsListProvider.future);
      final saved = await _csvChannel.invokeMethod<bool>('saveBackup', {'content': service.exportCsv(students), 'suggestedName': 'students.csv'});
      if (mounted) setState(() => message = saved == true ? 'تم حفظ ملف CSV.' : 'تم إلغاء الحفظ.');
    } catch (e) { if (mounted) setState(() => message = 'تعذر التصدير: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _preview() async {
    final user = ref.read(authControllerProvider).profile;
    if (user == null) return;
    setState(() => busy = true);
    try {
      final picked = await _csvChannel.invokeMethod<Map<dynamic, dynamic>>('openDocument');
      if (picked == null) return;
      final csv = utf8.decode(base64Decode(picked['bytesBase64'] as String));
      final preview = service.preview(csv, actor: user);
      if (!mounted) return;
      final shouldImport = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('معاينة الاستيراد'),
        content: Text('صفوف مبدئية: ${preview.validRows.length}\nأخطاء: ${preview.issues.length}\nصفوف مكررة: ${preview.duplicateRows.length}\n\nلا يتم حفظ أي صف قبل التأكيد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
          if (preview.canImport)
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('استيراد الصفوف المقبولة')),
        ],
      ));
      if (!mounted || shouldImport != true || !preview.canImport) return;
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الاستيراد الإضافي'),
        content: Text('سيتم إنشاء ${preview.validRows.length} طالبًا جديدًا فقط. لن يتم تعديل أو حذف أي طالب موجود.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد'))],
      ));
      if (confirmed == true) {
        final repo = ref.read(studentsRepositoryProvider);
        if (repo is! SupabaseStudentsRepository) throw StateError('مسار استيراد الطلبة غير متاح.');
        final created = await repo.appendStudentsFromCsv(actor: user, rows: preview.validRows);
        if (mounted) setState(() => message = 'تم إنشاء ${created.length} طالبًا. لم يتم تعديل أي سجل موجود.');
      }
    } catch (e) { if (mounted) setState(() => message = 'تعذر قراءة الملف: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('استيراد وتصدير الطلبة')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('يستخدم هذا المسار CSV متوافقًا مع Excel بترميز UTF-8. لا يتم استيراد student_code، ولا تُكتب البيانات أثناء المعاينة.'),
      const SizedBox(height: 20),
      FilledButton.icon(onPressed: busy ? null : _export, icon: const Icon(Icons.download), label: const Text('تصدير الطلبة المسموح بهم')),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: busy ? null : _preview, icon: const Icon(Icons.preview), label: const Text('معاينة ملف CSV')),
      if (busy) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      if (message != null) Padding(padding: const EdgeInsets.only(top: 20), child: Text(message!, textAlign: TextAlign.center)),
    ]),
  );
}
