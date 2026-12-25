import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/supabase_provider.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/administrative_documents_repository.dart';
import '../domain/administrative_document.dart';

const _documentChannel = MethodChannel('rawdat_al_quran/file_access');
final documentsRepositoryProvider = Provider((ref) => AdministrativeDocumentsRepository(ref.watch(supabaseClientProvider)));
final documentsProvider = FutureProvider.autoDispose<List<AdministrativeDocument>>((ref) => ref.watch(documentsRepositoryProvider).fetch());

class AdministrativeDocumentsScreen extends ConsumerStatefulWidget {
  const AdministrativeDocumentsScreen({super.key});
  @override ConsumerState<AdministrativeDocumentsScreen> createState() => _AdministrativeDocumentsScreenState();
}

class _AdministrativeDocumentsScreenState extends ConsumerState<AdministrativeDocumentsScreen> {
  bool busy = false;
  Future<void> _upload() async {
    final actor = ref.read(authControllerProvider).profile;
    if (actor == null || busy) return;
    setState(() => busy = true);
    try {
      final picked = await _documentChannel.invokeMethod<Map<dynamic, dynamic>>('openDocument');
      if (picked == null) return;
      final bytes = base64Decode(picked['bytesBase64'] as String);
      final name = picked['name'] as String? ?? 'document.bin';
      final mimeType = picked['mimeType'] as String?;
      final title = TextEditingController(text: name);
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('إضافة مستند إداري'),
        content: TextField(controller: title, decoration: const InputDecoration(labelText: 'العنوان')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('رفع'))],
      ));
      if (ok != true) return;
      await ref.read(documentsRepositoryProvider).upload(actor: actor, title: title.text, fileName: name, bytes: bytes, mimeType: mimeType);
      ref.invalidate(documentsProvider);
    } on FormatException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر رفع المستند: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر رفع المستند. تحقق من الاتصال والصلاحية.')));
    }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _delete(AdministrativeDocument doc) async {
    if (busy) return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('حذف المستند'), content: Text('هل تريد حذف «${doc.title}»؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
    ));
    if (ok != true) return;
    setState(() => busy = true);
    try { await ref.read(documentsRepositoryProvider).delete(doc); ref.invalidate(documentsProvider); }
    catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر حذف المستند بالكامل. قد يحتاج الملف أو السجل إلى معالجة إدارية.'))); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _download(AdministrativeDocument doc) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await ref.read(documentsRepositoryProvider).download(doc);
      final saved = await _documentChannel.invokeMethod<bool>('saveBytes', {
        'bytesBase64': base64Encode(bytes),
        'suggestedName': doc.title,
        'mimeType': _mimeTypeFor(doc.storagePath),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(saved == true ? 'تم حفظ المستند.' : 'تم إلغاء الحفظ.')));
    } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تنزيل المستند. تحقق من الاتصال والصلاحية.'))); }
    finally { if (mounted) setState(() => busy = false); }
  }

  String _mimeTypeFor(String path) {
    final ext = path.toLowerCase().split('.').last;
    return const {
      'pdf': 'application/pdf',
      'doc': 'application/msword',
      'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls': 'application/vnd.ms-excel',
      'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'txt': 'text/plain',
    }[ext] ?? 'application/octet-stream';
  }

  @override Widget build(BuildContext context) {
    final state = ref.watch(documentsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('المستندات الإدارية')),
      floatingActionButton: FloatingActionButton(onPressed: busy ? null : _upload, child: const Icon(Icons.upload_file)),
      body: state.when(loading: () => const Center(child: CircularProgressIndicator()), error: (e, _) => Center(child: Text('تعذر تحميل المستندات: $e')), data: (items) => items.isEmpty ? const Center(child: Text('لا توجد مستندات.')) : RefreshIndicator(onRefresh: () => ref.refresh(documentsProvider.future), child: ListView.builder(padding: const EdgeInsets.all(16), itemCount: items.length, itemBuilder: (_, i) { final doc = items[i]; return Card(child: ListTile(title: Text(doc.title), subtitle: Text(doc.createdAt.toLocal().toString().split('.').first), trailing: Wrap(children: [IconButton(icon: const Icon(Icons.download_outlined), onPressed: () => _download(doc)), IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(doc))]))); }))),
    );
  }
}
