import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/domain/user_profile.dart';
import '../domain/administrative_document.dart';

class AdministrativeDocumentsRepository {
  AdministrativeDocumentsRepository(this._client);
  final SupabaseClient? _client;
  static const bucket = 'admin_documents';
  static const maxBytes = 10 * 1024 * 1024;
  static const allowedExtensions = {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt'};

  Future<List<AdministrativeDocument>> fetch() async {
    final rows = await _require().from('documents').select().order('created_at', ascending: false);
    return (rows as List).map((e) => AdministrativeDocument.fromJson(e)).toList(growable: false);
  }

  Future<AdministrativeDocument> upload({
    required UserProfile actor,
    required String title,
    required String fileName,
    required Uint8List bytes,
    String? mimeType,
    String targetScope = 'all',
    List<String> targetIds = const [],
  }) async {
    if (title.trim().isEmpty) throw const FormatException('عنوان المستند مطلوب.');
    if (bytes.isEmpty || bytes.length > maxBytes) throw const FormatException('حجم الملف غير مسموح.');
    final normalizedName = fileName.replaceAll('\\', '/').split('/').last;
    final extension = normalizedName.toLowerCase().split('.').last;
    if (!allowedExtensions.contains(extension)) throw const FormatException('نوع الملف غير مسموح.');
    if (extension == 'pdf' && !_looksLikePdf(bytes)) {
      throw const FormatException('الملف لا يبدو ملف PDF صالحًا.');
    }
    if (targetScope != 'all' && targetScope != 'users' && targetScope != 'groups') {
      throw const FormatException('نطاق المستند غير صالح.');
    }
    final safeName = normalizedName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = 'admin-documents/${actor.id}/${DateTime.now().microsecondsSinceEpoch}_$safeName';
    final client = _require();
    final metadata = await client.from('documents').insert({
      'title': title.trim(), 'storage_path': path, 'target_scope': targetScope,
      'target_ids': targetIds, 'uploaded_by': actor.id,
    }).select().single();
    try {
      await client.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(upsert: false, contentType: _contentType(extension, mimeType)));
      return AdministrativeDocument.fromJson(metadata);
    } catch (error) {
      try {
        await client.from('documents').delete().eq('id', metadata['id']);
      } catch (cleanupError) {
        throw StateError('فشل رفع الملف وفشل تنظيف سجل Metadata: $cleanupError');
      }
      throw StateError('فشل رفع الملف وتم تنظيف سجل Metadata: $error');
    }
  }

  Future<Uint8List> download(AdministrativeDocument document) async =>
      _require().storage.from(bucket).download(document.storagePath);

  Future<void> delete(AdministrativeDocument document) async {
    final client = _require();
    try {
      await client.storage.from(bucket).remove([document.storagePath]);
    } catch (error) {
      throw StateError('تعذر حذف الملف من Storage؛ بقي سجل Metadata دون تغيير: $error');
    }
    try {
      await client.from('documents').delete().eq('id', document.id);
    } catch (error) {
      throw StateError('تم حذف الملف من Storage لكن بقي سجل Metadata ويحتاج معالجة: $error');
    }
  }

  SupabaseClient _require() => _client ?? (throw StateError('يتطلب إدارة المستندات اتصالاً بالإنترنت.'));
  bool _looksLikePdf(Uint8List bytes) =>
      bytes.length >= 5 && String.fromCharCodes(bytes.take(5)) == '%PDF-';

  String _contentType(String ext, String? pickedMimeType) {
    if (ext == 'pdf') return 'application/pdf';
    if (pickedMimeType != null && pickedMimeType.isNotEmpty &&
        pickedMimeType != 'application/octet-stream') return pickedMimeType;
    return const {'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'xls': 'application/vnd.ms-excel', 'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'txt': 'text/plain'}[ext] ?? 'application/octet-stream';
  }
}
