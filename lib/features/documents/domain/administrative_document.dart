class AdministrativeDocument {
  const AdministrativeDocument({
    required this.id,
    required this.title,
    required this.storagePath,
    required this.targetScope,
    required this.targetIds,
    required this.uploadedBy,
    required this.createdAt,
  });
  final String id;
  final String title;
  final String storagePath;
  final String targetScope;
  final List<String> targetIds;
  final String uploadedBy;
  final DateTime createdAt;

  factory AdministrativeDocument.fromJson(Map<String, dynamic> row) => AdministrativeDocument(
    id: row['id'] as String,
    title: row['title'] as String,
    storagePath: row['storage_path'] as String,
    targetScope: row['target_scope'].toString(),
    targetIds: (row['target_ids'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(growable: false),
    uploadedBy: row['uploaded_by'] as String,
    createdAt: DateTime.parse(row['created_at'] as String),
  );
}
